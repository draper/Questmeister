-- Questmeister Guide.lua (0.2.3, Dec 5 2026): Questmeister's own navigation, phase 1.
local _, QM = ...
local NAV, ZF = QM.NAV, QM.ZF
local asNumber, db, pcallVal, public = QM.asNumber, QM.db, QM.pcallVal, QM.public

-- What it does: plans a walk over our own road graph (RoadData.lua) with A*, guides the
-- player stop by stop (target, distance and compass in the docked bar, the path as dots on
-- the world map), moves on at each waypoint and stop, re-plans when the player strays or
-- changes continent, and ends on arrival, on the quest event, on Clear or on a new pick.
-- Not phase 1: walls inside towns that the graph does not know, flight paths, boats,
-- zeppelins, the tram, the minimap, and zones without road data (straight guidance there).
-- Updates are event driven (start and stop moving, zone changes, quest events, the map
-- opening, a click on the bar, /questmeister nav). No OnUpdate. Timers were ruled on (Dec 5
-- 2026, "Immediacy is key"): one C_Timer ticker runs while a route is guided and feeds the live
-- arrow and the minimap dots (Minimap.lua), on by default (navLiveArrow, navMinimap) and
-- cancelled whenever guiding stops. The route pulse (navDotPulse, Picker.lua) stays off.
local G = { gen = 0 }
NAV.G = G
G.ENTRY_YARDS = 400      -- a road node this close can be the way on or off the graph
G.ENTRY_K = 3
G.SNAP_YARDS = 120      -- within this of the line between the first two road nodes = already on that road
G.HAIRPIN_DEG = 90      -- a first road node that makes the route turn this much or more is to the rear: skip it
G.DIRECT_YARDS = 60      -- closer than this: walk straight
G.ENTRY_MAX = 1500       -- in a zone with a road graph, the nearest node joins even when farther than ENTRY_YARDS
G.GRAPH_MIN = 4          -- a zone with at least this many road nodes has a graph: routes stay on the roads
G.NOGRAPH_RATIO = 1.3    -- no graph in the zone: walk straight when that is shorter than 1.3x the road route
G.OFFROAD = 1.6          -- a yard off the roads costs this many road yards
G.OFFROAD_MAP = { [1453] = 3, [1437] = 3 } -- capital walls, and the Wetlands marsh and hills, make straight lines worse
G.ARRIVE_NODE = 18
G.ARRIVE_STOP = 12
G.STRAY_YARDS = 60
G.LEAVE_YARDS = 45       -- farther than this from the spot it waits at: guide again
G.TICK = 0.15            -- live arrow and minimap dots refresh
G.CHECK_EVERY = 7        -- a full check every 7 ticks (about 1 s)

local function P(msg)
    NAV.P(msg)
end

-- ------------------------------------------------------------------ geometry
local function world(p)
    if p and p.wx == nil and p.map and p.x and p.y then
        local wx, wy, wi = ZF.worldPos(p.map, p.x, p.y)
        p.wx, p.wy, p.wi = wx or false, wy or false, wi
    end
    return p and p.wx
end

local function yards(a, b)
    if not (world(a) and world(b)) or a.wi ~= b.wi then
        return nil
    end
    local dx, dy = a.wx - b.wx, a.wy - b.wy
    return math.sqrt(dx * dx + dy * dy)
end
G.yards = yards
G.world = world

-- Fractions of p on uiMap (may run past 0..1), or nil.
function G.onMap(p, map)
    if p.map == map then
        return p.x, p.y
    end
    if not (world(p) and C_Map and C_Map.GetMapPosFromWorldPos and CreateVector2D) then
        return nil
    end
    local _, pos = pcallVal(C_Map.GetMapPosFromWorldPos, p.wi, CreateVector2D(p.wx, p.wy), map)
    if type(pos) ~= "table" or type(pos.GetXY) ~= "function" then
        return nil
    end
    local x, y = pcallVal(pos.GetXY, pos)
    x, y = public(x), public(y)
    if type(x) == "number" and type(y) == "number" then
        return x, y
    end
    return nil
end

-- Compass from here to p ("N", "NE" ...), measured on the player's map.
function G.compass(here, p)
    local x, y = G.onMap(p, here.map)
    if not x then
        return nil
    end
    local dx, dy = x - here.x, here.y - y
    if math.abs(dx) < 0.0005 and math.abs(dy) < 0.0005 then
        return "here"
    end
    local deg = math.deg(math.atan2(dx, dy)) % 360
    local names = { "N", "NE", "E", "SE", "S", "SW", "W", "NW" }
    return names[(math.floor((deg + 22.5) / 45) % 8) + 1], math.atan2(-dx, dy)
end

-- Rotate a minimap-style arrow texture so it points at dest from here.
-- Same formula as G.arrowUpdate: compass angle minus GetPlayerFacing.
function G.aimTexture(tex, here, dest, facing, rgb)
    if not tex then
        return false
    end
    if rgb then
        pcall(tex.SetVertexColor, tex, rgb[1], rgb[2], rgb[3], 1)
    end
    local _, ang = here and dest and G.compass(here, dest)
    if type(ang) ~= "number" or type(facing) ~= "number" then
        return false
    end
    pcall(tex.SetRotation, tex, ang - facing)
    return true
end

-- Distance from p to the segment a-b, in yards (same continent only).
local function segYards(p, a, b)
    if not (world(p) and world(a) and world(b)) or p.wi ~= a.wi or a.wi ~= b.wi then
        return nil
    end
    local vx, vy = b.wx - a.wx, b.wy - a.wy
    local len2 = vx * vx + vy * vy
    local t = 0
    if len2 > 0 then
        t = math.max(0, math.min(1, ((p.wx - a.wx) * vx + (p.wy - a.wy) * vy) / len2))
    end
    local cx, cy = a.wx + vx * t - p.wx, a.wy + vy * t - p.wy
    return math.sqrt(cx * cx + cy * cy), t
end

-- ------------------------------------------------------------------ road graph
-- Built once from QM.NAV_ROADS (and rebuilt by /questmeister nav reload).
function G.graph()
    if G.g then
        return G.g
    end
    local data = QM.NAV_ROADS or { nodes = {}, edges = {} }
    local g = { list = {}, byKey = {}, adj = {}, bad = 0 }
    for key, n in pairs(data.nodes or {}) do
        local p = { key = key, map = n[1], x = n[2] / 100, y = n[3] / 100, label = n[4] }
        if world(p) then
            g.list[#g.list + 1] = p
            g.byKey[key] = p
            g.adj[p] = {}
        else
            g.bad = g.bad + 1
        end
    end
    g.edges = 0
    for _, e in ipairs(data.edges or {}) do
        local a, b = tostring(e):match("^(%S+)%s+(%S+)$")
        a, b = a and g.byKey[a], b and g.byKey[b]
        local d = a and b and yards(a, b)
        if d then
            g.adj[a][#g.adj[a] + 1] = { to = b, cost = d }
            g.adj[b][#g.adj[b] + 1] = { to = a, cost = d }
            g.edges = g.edges + 1
        else
            g.bad = g.bad + 1
        end
    end
    -- Road nodes per zone (a subzone map counts as its zone).
    g.zones = {}
    for _, p in ipairs(g.list) do
        local z = G.zoneOf(p.map) or p.map
        g.zones[z] = (g.zones[z] or 0) + 1
    end
    G.g = g
    return g
end

-- True when p's zone has a road graph (Duskwood, Elwynn, ...): routes there follow the roads.
function G.hasGraph(p)
    if not (p and p.map) then
        return false
    end
    local z = G.zoneOf(p.map) or p.map
    return (G.graph().zones[z] or 0) >= G.GRAPH_MIN
end

local function offroadCost(p, d)
    return d * (G.OFFROAD_MAP[p.map] or G.OFFROAD)
end

-- Up to ENTRY_K nodes within ENTRY_YARDS of p. With `other` (where the walk is going, or where
-- it came from) the nodes are ranked by the whole detour, yards to the node plus yards from the
-- node to `other` (the walk off the road costs OFFROAD per yard, as in the plan), so a node to the rear
-- the walker loses to one that is on the way. Without `other` the nearest comes first.
function G.near(p, other)
    local function cost(n, d)
        local h = other and yards(n, other)
        return offroadCost(p, d) + (h or 0)
    end
    local out = {}
    for _, n in ipairs(G.graph().list) do
        local d = yards(p, n)
        if d and d <= G.ENTRY_YARDS then
            out[#out + 1] = { node = n, d = d, c = cost(n, d) }
        end
    end
    if #out == 0 and G.hasGraph(p) then
        -- Far from every road in a zone that has roads: join at the best node of that zone.
        local z = G.zoneOf(p.map) or p.map
        local best, bd, bc
        for _, n in ipairs(G.graph().list) do
            if (G.zoneOf(n.map) or n.map) == z then
                local d = yards(p, n)
                local c = d and cost(n, d)
                if d and d <= G.ENTRY_MAX and (not bc or c < bc) then
                    best, bd, bc = n, d, c
                end
            end
        end
        if best then
            out[1] = { node = best, d = bd, c = bc }
        end
    end
    table.sort(out, function(a, b)
        return a.c < b.c
    end)
    while #out > G.ENTRY_K do
        out[#out] = nil
    end
    return out
end

-- Never start the route by walking back to a road node that is to the rear of the walker. The first
-- road node is skipped when the route would reach it and then turn 90 degrees or more (HAIRPIN_DEG) toward the next point and the node lies
-- within SNAP_YARDS of the straight line from the walker to that next point. Walking straight to the
-- next point is always shorter than going by the node, and the cut is only that narrow strip. Works on
-- the path list in place; the last point (the goal) is never removed.
function G.straightenStart(from, path)
    local cosMax = math.cos(math.rad(G.HAIRPIN_DEG))
    while #path >= 2 and not path[1].stop do
        local n1, q = path[1], path[2]
        local d1 = yards(from, n1)
        if not d1 then
            break
        end
        local drop = false
        local dq = yards(n1, q)
        local sd = segYards(n1, from, q)
        if d1 > 1 and dq and dq > 0 and sd and sd <= G.SNAP_YARDS then
            local cosT = ((n1.wx - from.wx) * (q.wx - n1.wx) + (n1.wy - from.wy) * (q.wy - n1.wy)) / (d1 * dq)
            drop = cosT <= cosMax
        end
        if not drop then
            break
        end
        table.remove(path, 1)
    end
end

-- A* from `from` to `to`. Returns path points (road nodes, then `to`), how it was found
-- ("roads", "direct", "direct: no road data here", "other continent"), and total yards.
function G.plan(from, to)
    local goal = { map = to.map, x = to.x, y = to.y, title = to.title, stop = true, arrive = to.arrive, verb = to.verb }
    local d = yards(from, goal)
    if not d then
        return { goal }, "other continent", nil
    end
    if d <= G.DIRECT_YARDS then
        return { goal }, "direct", d
    end
    if not NAV.on("navRoads") then
        return { goal }, "straight line", d
    end
    local starts, ends = G.near(from, goal), G.near(goal, from)
    if #starts == 0 or #ends == 0 then
        return { goal }, "direct: no road data here", d
    end
    -- In a zone with a road graph the straight line is never the bar to beat: hills, rivers and
    -- the ring around Twilight Grove are not in our data, the roads are. Without a graph a
    -- straight walk wins when it is shorter than 1.3 times the road route.
    local onGraph = G.hasGraph(from) or G.hasGraph(goal)
    local exitCost = {}
    for _, e in ipairs(ends) do
        exitCost[e.node] = offroadCost(goal, e.d)
    end
    local g, f, prev, open, closed = {}, {}, {}, {}, {}
    local function h(n)
        return yards(n, goal) or 0
    end
    for _, s in ipairs(starts) do
        g[s.node] = offroadCost(from, s.d)
        f[s.node] = g[s.node] + h(s.node)
        open[s.node] = true
    end
    local best, bestCost = nil, onGraph and math.huge or d * G.NOGRAPH_RATIO
    local adj = G.graph().adj
    while true do
        local cur, cf
        for n in pairs(open) do
            if not cf or f[n] < cf then
                cur, cf = n, f[n]
            end
        end
        if not cur or cf >= bestCost then
            break
        end
        open[cur] = nil
        closed[cur] = true
        if exitCost[cur] and g[cur] + exitCost[cur] < bestCost then
            best, bestCost = cur, g[cur] + exitCost[cur]
        end
        for _, e in ipairs(adj[cur]) do
            local n = e.to
            if not closed[n] then
                local ng = g[cur] + e.cost
                if not g[n] or ng < g[n] then
                    g[n], prev[n], f[n] = ng, cur, ng + h(n)
                    open[n] = true
                end
            end
        end
    end
    if not best then
        return { goal }, "direct", d
    end
    local rev = {}
    local n = best
    while n do
        rev[#rev + 1] = n
        n = prev[n]
    end
    local path, total, last = {}, 0, from
    for i = #rev, 1, -1 do
        local p = rev[i]
        path[#path + 1] = { map = p.map, x = p.x, y = p.y, wx = p.wx, wy = p.wy, wi = p.wi, label = p.label }
    end
    -- Already on the road between the first two nodes? Then the first node is to the rear of the walker:
    -- start at the second. (The nearest node can sit just to your rear, on the way back to town.)
    while #path >= 2 and path[1].wi and path[1].wi == path[2].wi do
        local sd, t = segYards(from, path[1], path[2])
        if sd and t and t > 0 and sd <= G.SNAP_YARDS then
            table.remove(path, 1)
        else
            break
        end
    end
    path[#path + 1] = goal
    G.straightenStart(from, path)
    -- Elwynn, the open farmland south of Goldshire: south of the town, west of the east road and
    -- east of Forest's Edge. The road graph has no road through this farmland, so a road route
    -- there joins the graph at a road node off to the side (the Westbrook road west of town) and
    -- the walker goes that way first, then back. When both ends of the leg are in the farmland and
    -- the first leg heads 30 degrees or more away from the goal, walk straight instead.
    if from.map == 1429 and goal.map == 1429 and #path >= 2 and not path[1].stop
        and from.y >= 0.66 and goal.y >= 0.66 and from.x >= 0.28 and from.x <= 0.52 and goal.x >= 0.28 and goal.x <= 0.52 then
        local vx1, vy1 = path[1].wx - from.wx, path[1].wy - from.wy
        local vx2, vy2 = goal.wx - from.wx, goal.wy - from.wy
        local l1 = math.sqrt(vx1 * vx1 + vy1 * vy1)
        local l2 = math.sqrt(vx2 * vx2 + vy2 * vy2)
        if l1 > 0 and l2 > 0 then
            local cosA = (vx1 * vx2 + vy1 * vy2) / (l1 * l2)
            if cosA < math.cos(math.rad(30)) then
                return { goal }, "direct", d
            end
        end
    end
    for _, p in ipairs(path) do
        total = total + (yards(last, p) or 0)
        last = p
    end
    return path, "roads", total
end

-- ------------------------------------------------------------------ prompt
-- "Turn in to <NPC> at <subzone>, <zone>" for a stop. Subzone comes from the area id of the
-- NPC's spawn (Questie) when it names something other than the zone.
-- The zone a map belongs to: a micro map (Northshire Valley inside Elwynn) counts as its parent.
function G.zoneOf(map)
    local m = tonumber(map)
    for _ = 1, 6 do
        local info = m and C_Map and C_Map.GetMapInfo and pcallVal(C_Map.GetMapInfo, m)
        if type(info) ~= "table" or tonumber(info.mapType) ~= 5 then
            return m
        end
        local parent = tonumber(info.parentMapID)
        if not parent or parent == 0 then
            return m
        end
        m = parent
    end
    return m
end

-- Same zone: the same map, or maps under the same zone (a subzone map counts as its parent).
function G.sameZone(a, b)
    if not (a and b and a.map and b.map) then
        return false
    end
    return a.map == b.map or G.zoneOf(a.map) == G.zoneOf(b.map)
end

-- The subzone a map point lies in, when the game has a child map there (Echo Ridge Mine), else nil.
function G.subzoneAt(map, x, y)
    if not (C_Map and C_Map.GetMapInfoAtPosition and map and x and y) then
        return nil
    end
    local info = pcallVal(C_Map.GetMapInfoAtPosition, map, x, y)
    if type(info) ~= "table" or tonumber(info.mapID) == tonumber(map) then
        return nil
    end
    local t = tonumber(info.mapType)
    local name = public(info.name)
    if (t == 4 or t == 5) and type(name) == "string" and name ~= "" then
        return name
    end
    return nil
end

function G.where(stop)
    local zone = ZF.mapName(stop.map) or ("map " .. tostring(stop.map))
    local sub = stop.area and ZF.zoneFeedAreaName(stop.area) or nil
    if sub == zone then
        sub = nil
    end
    if not sub then
        sub = G.subzoneAt(stop.map, stop.x, stop.y)
    end
    if sub == zone then
        sub = nil
    end
    return zone, sub, sub and (sub .. ", " .. zone) or zone
end

-- ------------------------------------------------------------------ next step
-- The one line the bar shows (Dec 5 2026: every click gives a clear next step):
--   pick up:  Talk to <giver> at <subzone>, <zone>
--   questing: Kill 10 Defias Trapper (3/10) near <subzone>, <zone>
--             Collect <item> (2/6) from <mob or object> at <subzone>, <zone>
--   turn in:  Turn in to <finisher> at <subzone>, <zone>
-- and once the player is at the spot, the action to take there (Accept ..., Turn in ...).
-- The name of an objective without its numbers: "3/12 Kobold Laborer", "Kobold Laborer slain: 3/12",
-- "Kobold Laborer: 3/12" all give "Kobold Laborer". The one count shown is ours (from the quest log).
local function stripCounts(text)
    local out = tostring(text or "")
    for _ = 1, 3 do
        out = (out:gsub("^%s*%d+%s*/%s*%d+%s*", ""))
        out = (out:gsub("%s*:?%s*%d+%s*/%s*%d+%s*$", ""))
        out = (out:gsub("%s*:%s*$", ""))
        out = (out:gsub("%s+slain$", ""))
        out = (out:gsub("%s+killed$", ""))
    end
    return (out:gsub("^%s+", ""):gsub("%s+$", ""))
end
G.stripCounts = stripCounts

-- First unfinished objective of a quest in the live log: { n, cls, name, have, need }.
function G.objective(qid)
    local list = qid and C_QuestLog and C_QuestLog.GetQuestObjectives and pcallVal(C_QuestLog.GetQuestObjectives, qid)
    if type(list) ~= "table" then
        return nil
    end
    for n, o in ipairs(list) do
        if type(o) == "table" and not o.finished then
            local text = tostring(o.text or "")
            local have, need = tonumber(o.numFulfilled), tonumber(o.numRequired)
            local ha, nb = text:match("(%d+)%s*/%s*(%d+)")
            if not (have and need) then
                have, need = tonumber(ha), tonumber(nb)
            end
            return { n = n, cls = tostring(o.type or ""), name = stripCounts(text), have = have, need = need }
        end
    end
    return nil
end

function G.objectiveLine(o, from, at)
    local count = (o.have and o.need) and string.format(" (%d/%d)", o.have, o.need) or ""
    local line
    if o.cls == "monster" then
        line = "Kill " .. o.name .. count
        return at and (line .. " near " .. at) or line
    elseif o.cls == "item" then
        line = "Collect " .. o.name .. count .. (from and (" from " .. from) or "")
    elseif o.cls == "object" then
        line = "Interact with " .. o.name .. count
    else
        line = "Complete: " .. o.name .. count
    end
    return at and (line .. " at " .. at) or line
end

function G.stepLine(st, stop)
    local _, _, at = G.where(stop)
    local who = stop.who
    local title = tostring(st.title or stop.title or "the quest")
    if stop.verb == "flightstart" then
        return string.format("Go to flight master %s at %s, then fly to %s", who or "the flight master", at, stop.toLabel or "the next flight point")
    elseif stop.verb == "fly" then
        return "Fly to " .. tostring(stop.fpLabel or at) .. (stop.note and (". " .. stop.note) or "")
    elseif stop.verb == "pickup" then
        if st.reached then
            return string.format("Accept %s from %s", title, who or "the quest giver")
        end
        return string.format("Talk to %s at %s", who or "the quest giver", at)
    elseif stop.verb == "turnin" then
        if st.reached then
            return string.format("Turn in %s to %s", title, who or "the quest ender")
        end
        return who and string.format("Turn in to %s at %s", who, at) or ("Turn in at " .. at)
    end
    local o = st.qid and G.objective(st.qid)
    if o then
        return G.objectiveLine(o, st.objFrom or stop.who, at)
    end
    return "Go to " .. at
end

function G.prompt(stop, st)
    return G.stepLine(st or { title = stop.title }, stop)
end

-- True when the stop is in another zone (another map) than the player.
function G.otherZone(here, stop)
    return here and stop and not G.sameZone(here, stop)
end

-- ------------------------------------------------------------------ guiding
-- stops: { { map, x, y, title, verb, who, area } ... }; meta: { num, color, title, qid, stage, source }.
function G.Start(stops, meta)
    G.Stop(true)
    if type(stops) ~= "table" or #stops == 0 then
        return false, "no stops"
    end
    G.gen = G.gen + 1
    meta = meta or {}
    G.st = {
        stops = stops, idx = 1, num = meta.num or 1, color = meta.color, title = meta.title,
        qid = meta.qid, stage = meta.stage, source = meta.source, gen = G.gen,
        objNum = meta.objNum, objCls = meta.objCls, objFrom = meta.objFrom,
    }
    G.flightLegs(G.st, 1)
    G.planLeg()
    G.listen()
    local st = G.st
    local here0 = NAV.playerPos()
    -- One chat line when the guide starts (never repeated by updates): the next step, then a
    -- short note on how far the plan reaches.
    local line = G.stepLine(st, stops[1])
    local note
    if st.how == "other continent" then
        note = "on the other continent: take a boat, zeppelin or portal; the bar plans a walk once you arrive there"
    elseif G.otherZone(here0, stops[1]) then
        if st.how == "roads" then
            note = string.format("head to %s, %d road points, %d yd", (G.where(stops[1])), #st.path - 1, st.legYards or 0)
        else
            local dir = here0 and G.compass(here0, stops[1])
            note = "head " .. (dir and dir ~= "here" and (dir .. " ") or "") .. "to " .. (G.where(stops[1]))
        end
    elseif not here0 then
        note = "your position is unknown"
    else
        note = (st.how == "roads") and (tostring(#st.path - 1) .. " road points") or tostring(st.how)
        if st.legYards then
            note = note .. string.format(", %d yd", st.legYards)
        end
    end
    P("Next step: " .. line .. " (" .. note .. ").")
    G.startTicker()
    G.refresh()
    return true
end

function G.planLeg()
    local st = G.st
    local here = NAV.playerPos()
    local stop = st.stops[st.idx]
    if not here then
        st.path, st.pi, st.how, st.legYards = { { map = stop.map, x = stop.x, y = stop.y, title = stop.title, stop = true } }, 1, "position unknown", nil
        return
    end
    world(here)
    if stop.verb == "fly" then
        -- The flight itself: a straight line to the landing point, no roads.
        local goal = { map = stop.map, x = stop.x, y = stop.y, title = stop.title, stop = true, arrive = stop.arrive, verb = "fly" }
        st.path, st.how, st.legYards = { goal }, "flight", yards(here, goal)
    else
        st.path, st.how, st.legYards = G.plan(here, stop)
    end
    st.pi = 1
    st.inst = here.wi
end

-- The rest of the walk from the current point: yards from p.
local function remaining(st, here)
    local d = yards(here, st.path[st.pi])
    if not d then
        return nil
    end
    for k = st.pi + 1, #st.path do
        d = d + (yards(st.path[k - 1], st.path[k]) or 0)
    end
    return d
end

-- One look at where the player is. Called from events only (and the live arrow when on).
function G.Check(reason)
    local st = G.st
    if not st then
        return
    end
    local here = NAV.playerPos()
    if not here then
        G.refresh()
        return
    end
    world(here)
    if st.inst ~= nil and here.wi ~= nil and here.wi ~= st.inst then
        G.planLeg() -- another continent (boat, tram, portal): plan again from here
    end
    -- Already in the stop's zone (walked, flew, or took a portal): the flight legs are not needed.
    G.dropFlights(st, here)
    -- Skip ahead to the nearest point still ahead (the player may have walked past some).
    local bestJ, bestD
    for j = st.pi, #st.path do
        local d = yards(here, st.path[j])
        if d and (not bestD or d < bestD) then
            bestJ, bestD = j, d
        end
    end
    if bestJ and bestJ > st.pi then
        st.pi = bestJ
    end
    local target = st.path[st.pi]
    local d = yards(here, target)
    if st.reached then
        -- At the spot, waiting for the quest event. Walking away resumes the guidance.
        if d and d > G.LEAVE_YARDS then
            st.reached = false
            G.planLeg()
        end
        G.refresh()
        return
    end
    if d then
        if target.stop and d <= (target.arrive or G.ARRIVE_STOP) then
            return G.arrive()
        elseif not target.stop and d <= G.ARRIVE_NODE and st.pi < #st.path then
            st.pi = st.pi + 1
        elseif st.pi > 1 and d > G.STRAY_YARDS then
            local off = segYards(here, st.path[st.pi - 1], target)
            if off and off > G.STRAY_YARDS then
                G.planLeg()
                G.strayNotice()
            end
        end
    end
    G.refresh()
end

-- Chat notice after an off-route replan: one short line with the next step (which names the
-- destination). Nothing else is printed for a replan. The same text is not printed again
-- until it changes, so a player who keeps straying while walking gets it once, not on each
-- reroute. Errors ("guide error", "live update stopped after an error") are not touched.
function G.strayNotice()
    local st = G.st
    if not st then
        return
    end
    local stop = st.stops[st.idx]
    if not stop then
        return
    end
    local msg = "Off route, new route from here. Next step: " .. G.stepLine(st, stop) .. "."
    if st.straySaid == msg then
        return
    end
    st.straySaid = msg
    P(msg)
end

-- Flights (Flight.lua). When the stop at idx is in another zone on this continent and a flight
-- plan exists, two stops go in before it: the nearest flight master, then the landing point.
function G.flightLegs(st, idx)
    local stop = st.stops[idx]
    st.flyAsked = st.flyAsked or {}
    if not (stop and not stop.fly and not st.flyAsked[stop] and NAV.Fly) then
        return false
    end
    local here = NAV.playerPos()
    if not here then
        return false
    end
    st.flyAsked[stop] = true      -- ask once per stop and guide run: after landing, the same stop is not planned again
    local plan = NAV.Fly.plan(here, stop)
    if not plan then
        return false
    end
    table.insert(st.stops, idx, plan.aStop)
    table.insert(st.stops, idx + 1, plan.bStop)
    return true
end

-- Take the flight stops out when the player is already in the zone of the real stop.
function G.dropFlights(st, here)
    local cur = st.stops[st.idx]
    if not (cur and cur.fly and here) then
        return false
    end
    local real, at
    for k = st.idx, #st.stops do
        if not st.stops[k].fly then
            real, at = st.stops[k], k
            break
        end
    end
    if not (real and G.sameZone(here, real)) then
        return false
    end
    if cur.verb == "fly" then
        -- On the flight leg: aboard, or at the landing point, the arrival check takes over.
        if UnitOnTaxi and UnitOnTaxi("player") then
            return false
        end
        local near = yards(here, cur)
        if near and near <= 150 then
            return false
        end
    end
    for _ = st.idx, at - 1 do
        table.remove(st.stops, st.idx)
    end
    G.planLeg()
    P("in " .. (G.where(real)) .. " already, walking on.")
    return true
end

function G.arrive()
    local st = G.st
    local s = st.stops[st.idx]
    if s.verb == "flightstart" then
        st.idx = st.idx + 1
        G.planLeg()
        P("Next step: " .. G.stepLine(st, st.stops[st.idx]) .. ".")
        return G.refresh()
    elseif s.verb == "fly" then
        P("landed near " .. tostring(s.fpLabel or s.title) .. ".")
        st.idx = st.idx + 1
        G.planLeg()
        P("Next step: " .. G.stepLine(st, st.stops[st.idx]) .. ".")
        return G.refresh()
    end
    if st.idx >= #st.stops then
        -- The last stop. The step is now the action there (Accept, Kill, Turn in); the quest
        -- events (accepted, objective done, turned in) move to the step after it.
        st.reached = true
        P("arrived: " .. G.stepLine(st, s) .. ".")
        return G.refresh()
    end
    P("arrived: " .. tostring(s.title or "stop " .. st.idx) .. ". On to the next stop.")
    st.idx = st.idx + 1
    G.flightLegs(st, st.idx)
    G.planLeg()
    G.refresh()
end

-- The next step of the same quest (accepted: its objectives; objective done: the next one or
-- the turn-in). Waits once for the log to catch up, then ends the guide.
function G.advance(tries)
    local st = G.st
    if not st then
        return
    end
    local qid, title = st.qid, st.title
    local PK = NAV.PK
    local ok = PK and PK.autoStep and PK.autoStep(qid)
    if ok then
        return
    end
    if (tries or 0) < 1 and C_Timer and C_Timer.After then
        C_Timer.After(0.6, function()
            if G.st and G.st.qid == qid then
                G.advance(1)
            end
        end)
        return
    end
    P("no further step known for " .. tostring(title) .. ".")
    G.Finish()
end

-- The route is done: drop the picker's routes too (they were for this route).
function G.Finish()
    G.Stop(true)
    if NAV.Pop then
        NAV.Pop.Hide("route done")   -- not in G.Stop: a step change stops and restarts, and the popup follows it
    end
    local PK = NAV.PK
    if PK and PK.chosen then
        PK.Clear()
    end
end

function G.Stop(quiet)
    G.cancelTicker()
    if G.arrow then
        G.arrow:Hide()
    end
    if NAV.MM then
        NAV.MM.hide("no route")
    end
    local had = G.st ~= nil
    G.st = nil
    if had and not quiet then
        P("guide stopped.")
    end
    return had
end

function G.Active()
    return G.st ~= nil
end

-- For PK.Draw: the points the picked route's dots follow (rest of this leg, later stops).
function G.PathFor(num)
    local st = G.st
    if not (st and st.num == num) then
        return nil
    end
    local out = {}
    for k = st.pi, #st.path do
        out[#out + 1] = st.path[k]
    end
    for k = st.idx + 1, #st.stops do
        out[#out + 1] = st.stops[k]
    end
    return out
end

local HOW = { flight = "Flight", roads = "Roads", direct = "Straight line", ["straight line"] = "Straight line", ["direct: no road data here"] = "Straight line", ["other continent"] = "Far", ["position unknown"] = "" }

function G.BarInfo()
    local st = G.st
    if not st then
        return nil
    end
    local here = NAV.playerPos()
    local stop = st.stops[st.idx]
    local target = st.path[st.pi]
    local rem = here and remaining(st, here)
    local dir = here and target and G.compass(here, target)
    local prog = 0
    if rem and st.legYards and st.legYards > 0 then
        prog = 1 - rem / st.legYards
    end
    local cross = G.otherZone(here, stop)
    local title = G.stepLine(st, stop)
    local realN, realAt = 0, 0
    for k, q in ipairs(st.stops) do
        if not q.fly then
            realN = realN + 1
            if k <= st.idx then
                realAt = realAt + 1
            end
        end
    end
    if realN > 1 then
        title = string.format("%s (%d/%d)", title, math.max(1, realAt), realN)
    end
    local nextLabel = (target and not target.stop and target.label) and ("Next: " .. target.label .. "\n") or ""
    local distText = (rem and string.format("%d yd", rem) or "") .. (dir and dir ~= "here" and (" " .. dir) or "")
    local tip = nextLabel .. "Route: " .. tostring(st.how) .. ". Source: " .. tostring(st.source or "?")
        .. "\nUpdates when you start or stop moving, change zone, open the map, or click this bar."
    if st.reached then
        distText = "here"
    elseif st.how == "other continent" then
        -- Across the sea: no straight line or path exists. Say where it is.
        local where = ZF.mapName(stop.map)
        distText = "Other continent" .. (where and (": " .. where) or "")
        -- Name the boat or zeppelin dock when Questie has one on this continent.
        local dock = NAV.Fly and NAV.Fly.dock(here)
        if dock then
            distText = distText .. string.format(" - %s: %s, %s", dock.k, dock.npc, dock.label)
        end
        tip = string.format("%s is on another continent (%s, %.1f, %.1f). Take a boat, zeppelin or portal; routes across the sea are not built yet. This bar plans a walk when you arrive on that continent.\nSource: %s",
            tostring(stop.title or st.title), tostring(where or ("map " .. tostring(stop.map))), (stop.x or 0) * 100, (stop.y or 0) * 100, tostring(st.source or "?"))
    elseif st.how == "position unknown" then
        distText = "position unknown"
    elseif cross then
        -- Another zone: "Head <direction> to <zone>", with the road distance when there is one.
        local d2 = here and G.compass(here, stop)
        distText = "Head " .. ((d2 and d2 ~= "here") and (d2 .. " ") or "") .. "to " .. (G.where(stop))
            .. (rem and (", " .. string.format("%d yd", rem)) or "")
    end
    return {
        num = st.num, color = st.color, title = title, quest = st.title,
        dist = distText,
        tag = st.reached and "HERE" or (st.how == "other continent") and "OTHER CONTINENT" or (HOW[st.how] or ""),
        progress = prog,
        tip = tip,
    }
end

function G.refresh()
    local PK = NAV.PK
    if PK then
        if PK.showBar then
            PK.showBar(false)
        end
        local W = PK.map and PK.map()
        if W and W.IsShown and W:IsShown() then
            PK.Draw()
        end
    end
    if NAV.Pop then
        NAV.Pop.Update()   -- the popup, if it is up, follows the step
    end
    G.live()
    if NAV.LS then
        local qid = G.st and G.st.qid
        if NAV.LS.chosen ~= qid and NAV.LS.queueRebuild then
            pcall(NAV.LS.queueRebuild)
        elseif NAV.LS.aimAll then
            pcall(NAV.LS.aimAll)
        end
    end
end

-- Everything that follows the player: the arrow and the minimap dots.
function G.live()
    G.arrowUpdate()
    if NAV.MM then
        NAV.MM.update()
    end
end

-- Quest events: a pickup ends when the quest is accepted; a questing stop moves to the
-- turn-in once the objectives are done.
function G.onQuest(event, a, b)
    local st = G.st
    if not st or not st.qid then
        return
    end
    if event == "QUEST_ACCEPTED" then
        if st.stage == "pickup" and (asNumber(a) == st.qid or asNumber(b) == st.qid) then
            P("picked up " .. tostring(st.title) .. ".")
            G.advance()
        end
    elseif event == "QUEST_TURNED_IN" then
        if asNumber(a) == st.qid then
            P("turned in " .. tostring(st.title) .. ".")
            G.Finish()
        end
    elseif event == "QUEST_LOG_UPDATE" and st.stage == "questing" then
        local done = C_QuestLog and C_QuestLog.IsComplete and public(pcallVal(C_QuestLog.IsComplete, st.qid))
        if done then
            if st.idx < #st.stops then
                st.idx = #st.stops
                st.stage = "turnin"
                P("objectives done for " .. tostring(st.title) .. ", on to the turn-in.")
                G.planLeg()
                G.refresh()
            else
                P("objectives done for " .. tostring(st.title) .. ".")
                G.advance()
            end
        else
            local o = G.objective(st.qid)
            if o and st.objNum and o.n ~= st.objNum then
                P("objective done for " .. tostring(st.title) .. ", on to the next one.")
                G.advance()
            else
                G.refresh() -- the count in the line follows the quest log
            end
        end
    end
end

-- ------------------------------------------------------------------ live ticker
-- One C_Timer ticker while a route is guided (never an OnUpdate script). It moves the live
-- arrow and the minimap dots every G.TICK and runs a full check about once a second. It runs
-- only when navLiveArrow or navMinimap is on, and is cancelled when guiding stops.
function G.liveOn()
    return NAV.on("navLiveArrow") or NAV.on("navMinimap")
end

function G.cancelTicker()
    if G.ticker then
        G.ticker:Cancel()
        G.ticker = nil
    end
end

-- Every tick: move on to the next road node once the player is at the current one, so the arrow
-- and the minimap dots always point at the next node, not at the far target.
function G.passNodes()
    local st = G.st
    if not (st and st.path and st.pi) then
        return false
    end
    local here = NAV.playerPos()
    if not here then
        return false
    end
    local moved = false
    while st.pi < #st.path and not st.path[st.pi].stop do
        local d = yards(here, st.path[st.pi])
        if d and d <= G.ARRIVE_NODE then
            st.pi = st.pi + 1
            moved = true
        else
            break
        end
    end
    return moved
end

-- The route as a node chain: "Darkshire > West road > ... > stop", from the next point on.
function G.chain(st)
    st = st or G.st
    if not (st and st.path) then
        return ""
    end
    local out = {}
    for k = st.pi or 1, #st.path do
        local p = st.path[k]
        out[#out + 1] = tostring(p.label or (p.stop and "stop") or "point")
    end
    return table.concat(out, " > ")
end

-- ROADS or STRAIGHT LINE (or FLIGHT, FAR) for the current leg.
function G.routeTag(st)
    st = st or G.st
    return st and string.upper(HOW[st.how] or tostring(st.how or "")) or ""
end

function G.tickBody(n)
    G.passNodes()
    if n % G.CHECK_EVERY == 0 then
        G.Check("tick")   -- also refreshes the arrow and the minimap
    else
        G.live()
    end
end

function G.startTicker()
    if G.ticker or not (G.st and G.liveOn() and C_Timer and C_Timer.NewTicker) then
        return
    end
    local n = 0
    local gen = G.st.gen
    G.ticker = C_Timer.NewTicker(G.TICK, function()
        if not (G.st and G.st.gen == gen and G.liveOn()) then
            G.cancelTicker()
            return
        end
        n = n + 1
        local ok, err = pcall(G.tickBody, n)
        if not ok then
            G.cancelTicker()   -- one error stops the ticker instead of repeating every tick
            P("live update stopped after an error: " .. tostring(err))
        end
    end)
end

-- After a setting changes: start the ticker when a route is guided and a live feature is on,
-- cancel it when none is, and redraw.
function G.syncTicker()
    if G.st and G.liveOn() then
        G.startTicker()
    else
        G.cancelTicker()
    end
    G.live()
end

function G.arrowUpdate()
    if not (G.st and NAV.on("navLiveArrow")) then
        if G.arrow then
            G.arrow:Hide()
        end
        return
    end
    -- Lodestar already has live arrows. The optional route bar is the only
    -- other place this arrow may sit; do not create or show the bar for it,
    -- and never park it at the top of the screen.
    local bar = NAV.Bar and NAV.Bar.frame
    if not (bar and bar.IsShown and bar:IsShown()) then
        if G.arrow then
            G.arrow:Hide()
        end
        return
    end
    local f = G.arrow
    if not f then
        f = CreateFrame("Frame", "QuestmeisterNavArrow", UIParent)
        f:SetSize(44, 44)
        f.tex = f:CreateTexture(nil, "ARTWORK")
        f.tex:SetAllPoints(f)
        f.tex:SetTexture("Interface\\Minimap\\MinimapArrow")
        G.arrow = f
    end
    f:ClearAllPoints()
    f:SetPoint("TOP", bar, "BOTTOM", 0, -4)
    local here = NAV.playerPos()
    local target = G.st.path[G.st.pi]
    local _, ang = here and target and G.compass(here, target)
    local facing = GetPlayerFacing and public(pcallVal(GetPlayerFacing))
    if type(ang) ~= "number" or type(facing) ~= "number" then
        f:Hide()
        return
    end
    local c = G.st.color or { 1, 1, 1 }
    f.tex:SetVertexColor(c[1], c[2], c[3], 1)
    pcall(f.tex.SetRotation, f.tex, ang - facing)
    f:Show()
end

-- ------------------------------------------------------------------ recorder
-- /questmeister navrec on: saves where you start and stop moving and change zone, and
-- /questmeister navmark saves a marked spot, into QUESTMEISTER_DB.navRecord. Our own road
-- data comes from these (tools/navgraph.py). Capped at G.REC_MAX points. A 1 s C_Timer
-- ticker (never an OnUpdate script) also appends compressed samples: map, x, y, height
-- when UnitPosition returns a third number, ADT tile from world yards, zone and subzone
-- text, and swim / fly / mount / closed-space flags. Stamp clientBuild and dataVer at the
-- moment data is recorded.
G.REC_MAX = 5000
G.SAMP_VER = 1
G.SAMP_TICK = 1
G.PACK_MAX = 120000
G.TILE_YD = 1600 / 3

local KCODE = { tick = 0, start = 1, stop = 2, zone = 3, mark = 4 }
local KNAME = { [0] = "tick", [1] = "start", [2] = "stop", [3] = "zone", [4] = "mark" }

local function splitBy(s, sep)
    local out, start, n = {}, 1, #s
    while true do
        local at
        for i = start, n do
            if string.sub(s, i, i) == sep then
                at = i
                break
            end
        end
        if not at then
            out[#out + 1] = string.sub(s, start)
            return out
        end
        out[#out + 1] = string.sub(s, start, at - 1)
        start = at + 1
        if start > n + 1 then
            out[#out + 1] = ""
            return out
        end
    end
end

local function flagOf(name)
    local fn = _G[name]
    if type(fn) ~= "function" then
        return nil
    end
    local ok, v = pcall(fn)
    if not ok then
        return nil
    end
    return v and true or false
end

local function closedSpace()
    local fn = _G["Is" .. "In" .. "doors"]
    if type(fn) ~= "function" then
        return nil
    end
    local ok, v = pcall(fn)
    if not ok then
        return nil
    end
    return v and true or false
end

local function internPlace(r, name)
    if type(name) ~= "string" or name == "" then
        return 0
    end
    r.places = r.places or {}
    local list = r.places
    for n = 1, #list do
        if list[n] == name then
            return n
        end
    end
    if #list >= 256 then
        return 0
    end
    list[#list + 1] = name
    return #list
end

local function nowTime()
    if type(GetTime) == "function" then
        local ok, v = pcall(GetTime)
        if ok and type(v) == "number" then
            return v
        end
    end
    if type(time) == "function" then
        local ok, v = pcall(time)
        if ok and type(v) == "number" then
            return v
        end
    end
    return 0
end

function G.clientBuild()
    if type(GetBuildInfo) ~= "function" then
        return nil
    end
    local ok, _ver, b = pcall(GetBuildInfo)
    if not ok then
        return nil
    end
    return tonumber(b)
end

-- ADT tile from world yards: 64x64 tiles per continent, 533.33 yd each (1600/3),
-- centre offset 32. col = floor(32 - wy / size), row = floor(32 - wx / size),
-- using wx, wy as returned by C_Map.GetWorldPosFromMapPos / ZF.worldPos.
function G.adtTile(wx, wy)
    if type(wx) ~= "number" or type(wy) ~= "number" then
        return nil, nil
    end
    local size = G.TILE_YD
    return math.floor(32 - wy / size), math.floor(32 - wx / size)
end

function G.apiLimits()
    local out = {
        mapPos = type(C_Map) == "table" and type(C_Map.GetPlayerMapPosition) == "function",
        bestMap = type(C_Map) == "table" and type(C_Map.GetBestMapForUnit) == "function",
        worldPos = type(C_Map) == "table" and type(C_Map.GetWorldPosFromMapPos) == "function",
        unitPos = type(UnitPosition) == "function",
        height = false,
        heightNote = "UnitPosition is not present, so height is not stored.",
        zoneText = type(GetZoneText) == "function",
        subZoneText = type(GetSubZoneText) == "function",
        swim = type(_G.IsSwimming) == "function",
        fly = type(_G.IsFlying) == "function",
        mount = type(_G.IsMounted) == "function",
        closed = type(_G["Is" .. "In" .. "doors"]) == "function",
        walkable = false,
        walkableNote = "The 16001 client does not expose walkability or ADT surface flags to addons. Tile numbers are derived from world yards only, as context.",
    }
    if out.unitPos then
        local ok, _a, _b, c = pcall(UnitPosition, "player")
        if ok and type(c) == "number" then
            out.height = true
            out.heightVal = c
            out.heightNote = "UnitPosition returned a third number (" .. tostring(c) .. "). Stored as height. On some classic clients this value is 0 or unused; it is still logged when it is a number."
        elseif ok then
            out.height = false
            out.heightNote = "UnitPosition is present but the third return is " .. type(c) .. ", so height is not stored."
        else
            out.heightNote = "UnitPosition raised an error; height is not stored."
        end
    end
    return out
end

function G.capture()
    local here = NAV.playerPos()
    if not here then
        return nil
    end
    local wx, wy, wi
    if type(here.wx) == "number" and type(here.wy) == "number" then
        wx, wy, wi = here.wx, here.wy, here.wi
    elseif ZF and ZF.worldPos then
        wx, wy, wi = ZF.worldPos(here.map, here.x, here.y)
    end
    local ux, uy, uz, inst
    if type(UnitPosition) == "function" then
        local ok, a, b, c, d = pcall(UnitPosition, "player")
        if ok then
            -- UnitPosition returns y, x, z, instance on classic-style clients.
            uy, ux, uz, inst = a, b, c, d
        end
    end
    local z, hasZ = nil, false
    if type(uz) == "number" then
        z, hasZ = uz, true
    end
    if wx == nil and type(ux) == "number" and type(uy) == "number" then
        wx, wy = ux, uy
        wi = inst
    end
    local col, row = G.adtTile(wx, wy)
    local zoneName, subName
    if type(GetZoneText) == "function" then
        local ok, v = pcall(GetZoneText)
        if ok and type(v) == "string" then
            zoneName = v
        end
    end
    if type(GetSubZoneText) == "function" then
        local ok, v = pcall(GetSubZoneText)
        if ok and type(v) == "string" then
            subName = v
        end
    end
    local flags = 0
    if flagOf("IsSwimming") then
        flags = flags + 1
    end
    if flagOf("IsFlying") then
        flags = flags + 2
    end
    if flagOf("IsMounted") then
        flags = flags + 4
    end
    local closed = closedSpace()
    if closed then
        flags = flags + 8
    end
    if hasZ then
        flags = flags + 16
    end
    return {
        map = here.map,
        x = math.floor(here.x * 1000 + 0.5) / 10,
        y = math.floor(here.y * 1000 + 0.5) / 10,
        wx = wx, wy = wy, wi = wi or inst,
        z = z, hasZ = hasZ,
        col = col, row = row,
        zone = zoneName, sub = subName,
        flags = flags,
        closed = closed,
        t = nowTime(),
    }
end

function G.stampRec(r)
    if type(r) ~= "table" then
        return
    end
    r.dataVer = r.dataVer or G.SAMP_VER
    if not r.clientBuild then
        r.clientBuild = G.clientBuild()
    end
end

function G.packReset()
    G.packState = nil
end

function G.packAppend(r, cap, kname)
    if type(r) ~= "table" or type(cap) ~= "table" then
        return false
    end
    if type(r.packed) ~= "string" then
        r.packed = string.format("QM1|%d|%s|%d", r.dataVer or G.SAMP_VER, tostring(r.clientBuild or 0), r.session or 0)
    end
    if #r.packed >= G.PACK_MAX or (r.nPack or 0) >= G.REC_MAX then
        return false
    end
    local k = KCODE[kname] or 0
    local x10 = math.floor((cap.x or 0) * 10 + 0.5)
    local y10 = math.floor((cap.y or 0) * 10 + 0.5)
    local z10
    if cap.hasZ then
        z10 = math.floor((cap.z or 0) * 10 + 0.5)
    end
    local t10 = math.floor((cap.t or 0) * 10 + 0.5)
    local zix = internPlace(r, cap.zone)
    local six = internPlace(r, cap.sub)
    local col, row = cap.col, cap.row
    local prev = G.packState
    local chunk
    if not prev then
        chunk = string.format(";A,%d,%d,%d,%d,%s,%s,%s,%d,%d,%d,%d",
            t10, cap.map or 0, x10, y10,
            z10 and tostring(z10) or "",
            col and tostring(col) or "",
            row and tostring(row) or "",
            cap.flags or 0, k, zix, six)
    else
        local zfield
        if z10 == nil then
            zfield = ""
        elseif prev.z10 == nil then
            zfield = "A" .. tostring(z10)
        else
            zfield = tostring(z10 - prev.z10)
        end
        local colField
        if col == nil then
            colField = ""
        elseif prev.col == nil then
            colField = "A" .. tostring(col)
        else
            colField = tostring(col - prev.col)
        end
        local rowField
        if row == nil then
            rowField = ""
        elseif prev.row == nil then
            rowField = "A" .. tostring(row)
        else
            rowField = tostring(row - prev.row)
        end
        chunk = string.format(";D,%d,%d,%d,%d,%s,%s,%s,%d,%d,%d,%d",
            t10 - prev.t10, (cap.map or 0) - (prev.map or 0), x10 - prev.x10, y10 - prev.y10,
            zfield, colField, rowField,
            cap.flags or 0, k, zix, six)
    end
    if #r.packed + #chunk > G.PACK_MAX then
        return false
    end
    r.packed = r.packed .. chunk
    G.packState = { t10 = t10, map = cap.map or 0, x10 = x10, y10 = y10, z10 = z10, col = col, row = row }
    r.nPack = (r.nPack or 0) + 1
    return true
end

local function numField(s, prev, isAbs)
    if s == nil or s == "" then
        return nil
    end
    if string.sub(s, 1, 1) == "A" then
        return tonumber(string.sub(s, 2))
    end
    local n = tonumber(s)
    if n == nil then
        return nil
    end
    if isAbs or prev == nil then
        return n
    end
    return prev + n
end

function G.packDecode(src, places)
    local s, pl, session
    if type(src) == "table" then
        s, pl, session = src.packed, src.places, src.session
    else
        s, pl = src, places
    end
    if type(s) ~= "string" or string.sub(s, 1, 4) ~= "QM1|" then
        return nil, "not a compressed pack"
    end
    local parts = splitBy(s, ";")
    local head = splitBy(parts[1] or "", "|")
    local ver = tonumber(head[2])
    local build = tonumber(head[3])
    session = tonumber(head[4]) or session
    local samples = {}
    local prev
    for i = 2, #parts do
        local row = parts[i]
        if row ~= "" then
            local f = splitBy(row, ",")
            local tag = f[1]
            if tag == "S" then
                session = tonumber(f[2]) or session
                prev = nil
            elseif tag == "A" or tag == "D" then
                local abs = (tag == "A") or (prev == nil)
                local t10 = numField(f[2], prev and prev.t10, abs)
                local map = numField(f[3], prev and prev.map, abs)
                local x10 = numField(f[4], prev and prev.x10, abs)
                local y10 = numField(f[5], prev and prev.y10, abs)
                local z10 = numField(f[6], prev and prev.z10, abs)
                local col = numField(f[7], prev and prev.col, abs)
                local rowN = numField(f[8], prev and prev.row, abs)
                local flags = tonumber(f[9]) or 0
                local k = tonumber(f[10]) or 0
                local zix = tonumber(f[11]) or 0
                local six = tonumber(f[12]) or 0
                local cap = {
                    t = (t10 or 0) / 10,
                    map = map or 0,
                    x = (x10 or 0) / 10,
                    y = (y10 or 0) / 10,
                    z = z10 and (z10 / 10) or nil,
                    hasZ = z10 ~= nil,
                    col = col, row = rowN,
                    flags = flags,
                    k = KNAME[k] or "tick",
                    kCode = k,
                    zoneIx = zix, subIx = six,
                    s = session,
                }
                if type(pl) == "table" then
                    if zix > 0 then
                        cap.zone = pl[zix]
                    end
                    if six > 0 then
                        cap.sub = pl[six]
                    end
                end
                samples[#samples + 1] = cap
                prev = { t10 = t10, map = map, x10 = x10, y10 = y10, z10 = z10, col = col, row = rowN }
            end
        end
    end
    return { ver = ver, clientBuild = build, session = session, samples = samples, places = pl }
end

function G.rec()
    local d = db()
    if type(d.navRecord) ~= "table" then
        d.navRecord = { on = false, session = 0, pts = {} }
    end
    if type(d.navRecord.pts) ~= "table" then
        d.navRecord.pts = {}
    end
    return d.navRecord
end

function G.syncRecTicker()
    if G.recTicker then
        pcall(function()
            G.recTicker:Cancel()
        end)
        G.recTicker = nil
    end
    local r = G.rec()
    if r.on and C_Timer and C_Timer.NewTicker then
        G.recTicker = C_Timer.NewTicker(G.SAMP_TICK, function()
            if not G.rec().on then
                G.syncRecTicker()
                return
            end
            pcall(G.record, "tick")
        end)
    end
end

function G.record(what, label)
    local r = G.rec()
    if not r.on and what ~= "mark" then
        return false
    end
    G.stampRec(r)
    if (r.nPack or 0) >= G.REC_MAX then
        return false
    end
    local cap = G.capture()
    if not cap then
        return false
    end
    local eventPt = (what ~= "tick")
    if eventPt then
        if #r.pts >= G.REC_MAX then
            return false
        end
        r.pts[#r.pts + 1] = {
            m = cap.map, x = cap.x, y = cap.y,
            k = what, s = r.session, l = label,
        }
    end
    G.packAppend(r, cap, what)
    return true
end

function G.RecordCommand(arg)
    local r = G.rec()
    arg = tostring(arg or "")
    if arg == "" or arg == "on" then
        r.on = true
        r.session = (r.session or 0) + 1
        G.stampRec(r)
        if type(r.packed) == "string" and r.packed ~= "" then
            r.packed = r.packed .. string.format(";S,%d", r.session)
        end
        G.packReset()
        G.listen()
        G.syncRecTicker()
        P("recording road points (session " .. r.session .. "): start and stop moving along roads, /questmeister navmark at bends and crossings. A 1 s ticker also stores compressed samples.")
    elseif arg == "off" then
        r.on = false
        G.syncRecTicker()
        P("road recording off, " .. #r.pts .. " points, " .. tostring(r.nPack or 0) .. " compressed samples (written at logout or /reload).")
    elseif arg == "clear" then
        r.pts = {}
        r.packed = nil
        r.places = nil
        r.nPack = nil
        r.clientBuild = nil
        r.dataVer = nil
        G.packReset()
        if r.on then
            G.stampRec(r)
        end
        P("recorded road points and compressed samples cleared.")
    elseif arg == "status" then
        P("road recording " .. (r.on and "on" or "off") .. ", " .. #r.pts .. " points, " .. tostring(r.nPack or 0) .. " compressed samples, stamped for client build " .. tostring(r.clientBuild or "none") .. ". /questmeister navrec on | off | clear, /questmeister navmark [label]")
    else
        P("unknown navrec option: " .. arg .. ". Use /questmeister navrec, navrec status, navrec off, or navrec clear.")
    end
end

-- Load-time stamp check. Compare GetBuildInfo with the RoadData / navRecord stamp.
-- When they differ, rebuild the graph with G.graph(). Warn once per session in the
-- chat frame if the builds do not match or if entries fail to resolve. Never uses
-- RaidWarning, UIErrorsFrame, or a banner at the top of the screen.
function G.resetClientWarn()
    G.clientWarned = nil
    G.clientLast = nil
end

function G.chatWarn(msg)
    local line = "|cff88ccffQuestmeister|r " .. tostring(msg)
    local chat = rawget(_G, "DEFAULT_CHAT_FRAME")
    if type(chat) == "table" and type(chat.AddMessage) == "function" then
        chat:AddMessage(line)
    else
        print(line)
    end
    return line
end

function G.CheckClient()
    if G.clientWarned then
        return G.clientLast or { already = true }
    end
    local cur = G.clientBuild()
    local data = QM.NAV_ROADS or {}
    local stamped = tonumber(data.clientBuild)
    local recBuild
    local okd, d = pcall(db)
    if okd and type(d) == "table" and type(d.navRecord) == "table" then
        recBuild = tonumber(d.navRecord.clientBuild)
    end
    local mismatch = (stamped and cur and stamped ~= cur) and true or false
    local recMismatch = (recBuild and cur and recBuild ~= cur) and true or false
    -- Always rebuild and run the graph check at load (same resolve pass as
    -- /questmeister nav status). Forced when the stamp does not match, per the 0.2.3 brief.
    G.g = nil
    local g = G.graph()
    local bad = (g and g.bad) or 0
    local result = { cur = cur, stamped = stamped, rec = recBuild, mismatch = mismatch or recMismatch, bad = bad }
    G.clientLast = result
    if not (mismatch or recMismatch or bad > 0) then
        return result
    end
    G.clientWarned = true
    local bits = {}
    if mismatch then
        bits[#bits + 1] = "road data was stamped for client build " .. tostring(stamped) .. ", this client is " .. tostring(cur)
    end
    if recMismatch then
        bits[#bits + 1] = "a walk recording was stamped for client build " .. tostring(recBuild) .. ", this client is " .. tostring(cur)
    end
    if bad > 0 then
        if bad == 1 then
            bits[#bits + 1] = "1 road entry did not resolve to a world position"
        else
            bits[#bits + 1] = bad .. " road entries did not resolve to a world position"
        end
    end
    G.chatWarn(table.concat(bits, "; ") .. ".")
    return result
end
-- ------------------------------------------------------------------ events
G.ev = CreateFrame("Frame")
G.EVENTS = {
    "PLAYER_STARTED_MOVING", "PLAYER_STOPPED_MOVING", "ZONE_CHANGED",
    "ZONE_CHANGED_NEW_AREA", "PLAYER_ENTERING_WORLD", "QUEST_ACCEPTED", "QUEST_LOG_UPDATE",
    "MINIMAP_UPDATE_ZOOM", "QUEST_TURNED_IN",
}
function G.listen()
    if G.listening then
        return
    end
    G.listening = true
    for _, e in ipairs(G.EVENTS) do
        pcall(G.ev.RegisterEvent, G.ev, e)
    end
    local W = rawget(_G, "WorldMapFrame")
    if W and W.HookScript and not G.mapHooked then
        G.mapHooked = true
        pcall(W.HookScript, W, "OnShow", function()
            if G.st then
                G.Check("map")
            end
        end)
    end
    local bar = NAV.Bar and NAV.Bar.ensure and NAV.Bar.ensure()
    if bar and not G.barHooked then
        G.barHooked = true
        bar:SetScript("OnMouseUp", function()
            G.Check("click")
        end)
    end
end

local REC_WHAT = { PLAYER_STARTED_MOVING = "start", PLAYER_STOPPED_MOVING = "stop", ZONE_CHANGED = "zone", ZONE_CHANGED_NEW_AREA = "zone" }
G.ev:SetScript("OnEvent", function(_, event, a, b)
    if REC_WHAT[event] then
        pcall(G.record, REC_WHAT[event])
    end
    if not G.st then
        return
    end
    local ok, err
    if event == "QUEST_ACCEPTED" or event == "QUEST_LOG_UPDATE" or event == "QUEST_TURNED_IN" then
        ok, err = pcall(G.onQuest, event, a, b)
    elseif event == "MINIMAP_UPDATE_ZOOM" then
        ok, err = pcall(G.live)
    else
        ok, err = pcall(G.Check, event)
    end
    if not ok then
        P("guide error: " .. tostring(err))
    end
end)

-- /questmeister nav ...
function G.Command(arg)
    arg = tostring(arg or "")
    if arg == "" or arg == "status" then
        local g = G.graph()
        local st = G.st
        local roads = QM.NAV_ROADS or {}
        P(string.format("own navigation %s, live arrow %s, minimap route %s, route pulse %s, ticker %s, road graph: %d points, %d roads%s, stamped for client build %s (data version %s), this client %s.",
            NAV.on("navOwn") and "on" or "off (picks go to Shortest Path Forever)", NAV.on("navLiveArrow") and "on" or "off",
            NAV.on("navMinimap") and "on" or "off",
            NAV.on("navDotPulse") and "on" or "off", G.ticker and "running" or "stopped",
            #g.list, g.edges, g.bad > 0 and (", " .. g.bad .. " entries skipped") or "",
            tostring(roads.clientBuild or "?"), tostring(roads.version or "?"), tostring(G.clientBuild() or "?")))
        if st then
            local info = G.BarInfo()
            P("guiding route " .. tostring(st.num) .. ": " .. tostring(info and info.title) .. ", " .. tostring(info and info.dist) .. ", " .. tostring(st.how) .. ", point " .. st.pi .. " of " .. #st.path .. ".")
        end
    elseif arg == "refresh" then
        if G.st then
            G.Check("manual")
        else
            P("no route is being guided.")
        end
    elseif arg == "replan" then
        if G.st then
            G.planLeg()
            G.refresh()
            P("route planned again from here.")
        end
    elseif arg == "stop" then
        if NAV.Pop then
            NAV.Pop.Hide("stopped")
        end
        if not G.Stop(false) then
            P("no route is being guided.")
        end
    elseif arg == "reload" then
        G.g = nil
        local g = G.graph()
        P("road graph rebuilt: " .. #g.list .. " points, " .. g.edges .. " roads.")
    elseif arg == "on" or arg == "off" then
        db().settings.navOwn = (arg == "on")
        P("own navigation " .. arg .. (arg == "off" and ": picks go to Shortest Path Forever when its integration is on." or "."))
    elseif arg == "arrow on" or arg == "arrow off" then
        db().settings.navLiveArrow = (arg == "arrow on")
        G.syncTicker()
        P("live arrow " .. (arg == "arrow on" and "on (a 0.15 s timer runs while a route is guided)" or "off"))
    elseif arg == "roads on" or arg == "roads off" then
        db().settings.navRoads = (arg == "roads on")
        G.g = nil
        if G.st then
            G.planLeg()
            G.refresh()
        end
        P("road routing " .. (arg == "roads on" and "on: routes follow the road graph where a zone has one" or "off: straight lines") .. ".")
    elseif arg == "flights on" or arg == "flights off" then
        db().settings.navFlights = (arg == "flights on")
        P("route through flight masters " .. (arg == "flights on" and "on" or "off") .. ".")
    elseif arg == "bar" or arg == "bar panel" or arg == "bar minimap" or arg == "bar top" then
        local B = NAV.Bar
        if arg ~= "bar" and B then
            B.setMode(string.sub(arg, 5))
        end
        P("route bar sits at: " .. (B and B.mode() or "panel") .. " (panel = under the Questmeister panel, minimap = under the minimap, top = top of the screen).")
    elseif arg == "popup on" or arg == "popup off" then
        db().settings.navPopup = (arg == "popup on")
        if arg == "popup off" and NAV.Pop then
            NAV.Pop.Hide("setting off")
        end
        P("next-step popup " .. (arg == "popup on" and "on" or "off"))
    elseif arg == "minimap on" or arg == "minimap off" then
        db().settings.navMinimap = (arg == "minimap on")
        G.syncTicker()
        P("minimap route " .. (arg == "minimap on" and "on (a 0.15 s timer runs while a route is guided)" or "off"))
    elseif arg == "minimap inside on" or arg == "minimap inside off" or arg == "minimap inside auto" then
        db().settings.navMinimapInside = (arg ~= "minimap inside auto") and (arg == "minimap inside on") or nil
        G.live()
        P("minimap zoom radius: " .. (arg == "minimap inside auto" and "automatic" or (arg == "minimap inside on" and "inside" or "outside")) .. ".")
    elseif arg == "pulse on" or arg == "pulse off" then
        NAV.PK.setPulse(arg == "pulse on")
    else
        P("/questmeister nav [status | refresh | replan | stop | on | off | arrow on | arrow off | roads on | roads off | flights on | flights off | bar panel|minimap|top | popup on | popup off | minimap on | minimap off | minimap inside on|off|auto | pulse on | pulse off | reload]")
    end
end

-- Load-time stamp check. After PLAYER_LOGIN, a short C_Timer.After compares this
-- client's GetBuildInfo build with the RoadData and navRecord stamps. When they
-- differ, the graph is rebuilt (G.graph). One chat warning per session if the
-- builds do not match or if entries fail to resolve. Chat only (DEFAULT_CHAT_FRAME);
-- never RaidWarning, UIErrorsFrame, or a banner at the top of the screen.
do
    local boot = CreateFrame("Frame")
    pcall(boot.RegisterEvent, boot, "PLAYER_LOGIN")
    boot:SetScript("OnEvent", function(self, ev)
        pcall(self.UnregisterEvent, self, ev)
        local go = function()
            pcall(G.CheckClient)
        end
        if C_Timer and C_Timer.After then
            C_Timer.After(1, go)
        else
            go()
        end
    end)
end
