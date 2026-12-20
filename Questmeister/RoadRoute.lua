-- Questmeister RoadRoute.lua (0.2.7.20): road routes over the graph in RoadGraphData.lua.
-- The straight line stays the default. A road route is used only when the terrain gate
-- flags the straight line, or the target is on another map. Pure data and arithmetic: no
-- frames. Lodestar.lua asks for the mode, the next node to aim at and the
-- numbers for line 2, and restarts the recompute timer.
--
-- Cost of a hop, in seconds:
--   walking   yards at the run speed
--   flight    boarding plus yards at the flight speed (or a fare based guess)
--   danger    a foot hop whose mob level is more than MARGIN above the character costs
--             DANGER_SECS * (level over MARGIN) extra seconds; 0 when it is not higher
-- Nodes come in two foot groups (north and south) that only flights join.
local _, QM = ...
local RR = {}
QM.RoadRoute = RR

RR.DANGER_SECS = 12        -- seconds per level over the margin (one tunable constant)
RR.MARGIN = 3              -- mobs this many levels above the character cost nothing
RR.ADVANCE_YD = 25         -- within this many yards of a node: on to the next one
RR.CHAIN_NEAR_YD = 150     -- 0.2.7.24: standing this close to an intermediate landing keeps the chain
RR.RECALC_SECS = 8         -- timer cadence for fresh routes
RR.MAX_SNAP_YD = 1500      -- no node this near the player or the target: no road route
RR.RUN_YD_PER_MIN = 450    -- same as the walking time used everywhere else
RR.FLY_YD_PER_SEC = 25
RR.FLY_BOARD_SECS = 30
RR.FLIGHT_OVERHEAD_SECS = 30   -- 0.2.7.23: extra cost per flight leg, so walking wins near-ties
RR.FLIGHT_FARE_SECS = 10       -- 0.2.7.23: small fare cost per flight leg, kept light
RR.FLY_FARE_SECS = 0.6     -- seconds per copper of fare when no yards can be worked out
RR.LINK_YD = 600           -- a road hop with no yards and no positions
RR.CITY_YD = 1500          -- yards per whole map width, same map fallback only
RR.FOOT = { road = true, bridge = true, tunnel = true, border = true }

RR.serial = 1
RR.cache = {}

local function nav()
    return QM.NAV
end

-- ------------------------------------------------------------------ flight knowledge
-- 0.2.7.21: which flight points this character has learned. On TAXIMAP_OPENED the taxi map
-- lists every node with its type; the ones marked known are saved per character (name and
-- realm) in SavedVariables, by taxi node name. No cache yet: flights are kept and labelled
-- "(if known)". Cache present: a flight to a node not in it is never used.
local function charKey()
    local name = UnitName and UnitName("player")
    local realm = GetRealmName and GetRealmName()
    if QM.public then
        name, realm = QM.public(name), QM.public(realm)
    end
    if type(name) ~= "string" or name == "" then
        return nil
    end
    return name .. "-" .. tostring(realm or "")
end

local function taxiStore()
    local d = QM.db and QM.db() or nil
    if type(d) ~= "table" then
        if type(_G.QUESTMEISTER_DB) ~= "table" then
            _G.QUESTMEISTER_DB = {}
        end
        d = _G.QUESTMEISTER_DB
    end
    if type(d.roadTaxi) ~= "table" then
        d.roadTaxi = {}
    end
    return d.roadTaxi
end

-- The learned set of this character, or nil when no cache exists yet.
function RR.knownTaxi()
    local key = charKey()
    local store = key and taxiStore()
    local rec = store and store[key]
    if type(rec) == "table" and type(rec.known) == "table" then
        return rec.known
    end
    return nil
end

local function lower(v)
    return type(v) == "string" and v:lower() or nil
end

RR.CONTINENTS = { 1414, 1415 }   -- Kalimdor, Eastern Kingdoms

-- The continent map (1414 or 1415) a map lies on, or nil.
function RR.continentOf(map)
    if not (map and C_Map and C_Map.GetMapInfo) then return nil end
    for _ = 1, 6 do
        if map == 1414 or map == 1415 then return map end
        local ok, info = pcall(C_Map.GetMapInfo, map)
        map = ok and type(info) == "table" and info.parentMapID or nil
        if not map or map == 0 then return nil end
    end
    return nil
end

-- The continent the player stands on, or nil when the client does not say.
function RR.playerContinent()
    local map = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player") or nil
    if QM.public then map = QM.public(map) end
    return RR.continentOf(tonumber(map))
end

-- Read the open taxi map and save what this character knows. True when saved.
function RR.recordTaxi()
    local n = NumTaxiNodes and NumTaxiNodes() or 0
    if QM.public then
        n = QM.public(n)
    end
    n = tonumber(n) or 0
    local key = charKey()
    local store = key and taxiStore()
    if not store then
        return false
    end
    -- Per continent: the flight map lists one continent at a time, so writing it over the whole
    -- set dropped the other continent's flight points. The open map decides the nodes of the
    -- continent the player stands on; the other continent keeps what this character knew. The
    -- continent API then refreshes every continent it lists.
    local prev = store[key]
    local known = {}
    if type(prev) == "table" and type(prev.known) == "table" then
        for nm, v in pairs(prev.known) do known[nm] = v end
    end
    local where = {}
    if type(prev) == "table" and type(prev.where) == "table" then
        for nm, c in pairs(prev.where) do where[nm] = c end
    end
    local here = n > 0 and RR.playerContinent() or nil
    local listed = {}
    if here then
        for nm in pairs(known) do
            if where[nm] == here then known[nm] = nil end
        end
    elseif n > 0 then
        known = {}
    end
    for i = 1, n do
        local nm = TaxiNodeName and TaxiNodeName(i)
        if QM.public then nm = QM.public(nm) end
        if type(nm) == "string" and nm ~= "" then listed[nm] = true end
    end
    for i = 1, n do
        local t = TaxiNodeGetType and TaxiNodeGetType(i)
        local nm = TaxiNodeName and TaxiNodeName(i)
        if QM.public then
            t, nm = QM.public(t), QM.public(nm)
        end
        if type(nm) == "string" and nm ~= "" and (t == "CURRENT" or t == "REACHABLE" or t == "DISTANT") then
            known[nm] = true
            local head = nm:match("^[^,]+") or nm
            known[head] = true
            if here then where[nm], where[head] = here, here end
        end
    end
    -- Every continent, when the client can list a continent's nodes. A node the open map listed
    -- keeps the open map's answer.
    local api = C_TaxiMap
    if type(api) == "table" and type(api.GetTaxiNodesForMap) == "function" then
        for _, map in ipairs(RR.CONTINENTS) do
            local ok, list = pcall(api.GetTaxiNodesForMap, map)
            if ok and type(list) == "table" then
                for _, nd in ipairs(list) do
                    local nm = type(nd) == "table" and nd.name or nil
                    if QM.public then nm = QM.public(nm) end
                    if type(nm) == "string" and nm ~= "" and not listed[nm] then
                        local head = nm:match("^[^,]+") or nm
                        if nd.isUndiscovered == false then
                            known[nm], known[head] = true, true
                            where[nm], where[head] = map, map
                        elseif nd.isUndiscovered == true then
                            known[nm], known[head] = nil, nil
                        end
                    end
                end
            end
        end
    end
    if n <= 0 and next(known) == nil then
        return false
    end
    store[key] = { known = known, where = where, v = 2 }
    RR.invalidate()
    return true
end

-- "learned", "unlearned" or "unconfirmed" (no cache yet) for a graph flight node.
function RR.taxiState(id)
    local known = RR.knownTaxi()
    if not known then
        return "unconfirmed"
    end
    local g = RR.ensure()
    local n = g and g.nodes[id]
    local town = n and lower((n.name or ""):gsub(" flight master$", ""))
    if not town then
        return "unlearned"
    end
    for nm in pairs(known) do
        local head = lower((tostring(nm):match("^[^,]+") or nm))
        if head and (head == town or head:sub(1, #town + 2) == town .. ", ") then
            return "learned"
        end
    end
    return "unlearned"
end

local function flightAllowed(edge)
    if not RR.knownTaxi() then
        return true
    end
    return RR.taxiState(edge.a) == "learned" and RR.taxiState(edge.b) == "learned"
end

-- ------------------------------------------------------------------ graph
local function dist(a, b)
    local N = nav()
    if not (a and b) then
        return nil
    end
    local d = N and N.yards and N.yards(a, b)
    if type(d) == "number" then
        return d
    end
    if a.map and a.map == b.map then
        return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) * RR.CITY_YD
    end
    return nil
end
RR.dist = dist

-- Build the graph from node and edge tables in the data file's format.
function RR.load(nodeTable, edgeTable)
    local g = { nodes = {}, adj = {}, list = {}, edges = 0 }
    for id, n in pairs(nodeTable or {}) do
        local p = {
            id = id, name = n.name, map = n.map, x = n.x / 100, y = n.y / 100,
            type = n.type, verified = n.verified and true or false,
        }
        g.nodes[id] = p
        g.adj[id] = {}
        g.list[#g.list + 1] = p
    end
    table.sort(g.list, function(a, b) return a.id < b.id end)
    for _, e in ipairs(edgeTable or {}) do
        local a, b = g.nodes[e.a], g.nodes[e.b]
        if a and b then
            local yd = e.yd
            if yd == nil and e.mode ~= "flight" then
                yd = dist(a, b) or RR.LINK_YD
            end
            local edge = { a = e.a, b = e.b, mode = e.mode or "road", yd = yd, danger = e.danger or 0, fare = e.fare }
            table.insert(g.adj[e.a], { to = e.b, edge = edge })
            table.insert(g.adj[e.b], { to = e.a, edge = edge })
            g.edges = g.edges + 1
        end
    end
    RR.graph = g
    RR.groups = nil
    RR.cache = {}
    RR.serial = RR.serial + 1
    return g
end

-- The data file's globals, loaded once.
function RR.ensure()
    if not RR.graph then
        local nodes, edges = _G.QM_ROAD_NODES, _G.QM_ROAD_EDGES
        if type(nodes) == "table" and type(edges) == "table" then
            RR.load(nodes, edges)
        end
    end
    return RR.graph
end

-- Foot groups: ids of nodes joined by walking (flights do not join). Returns
-- { [id] = group number }, group count.
function RR.footGroups()
    local g = RR.ensure()
    if not g then
        return {}, 0
    end
    local grp, count = {}, 0
    for _, n in ipairs(g.list) do
        if not grp[n.id] then
            count = count + 1
            grp[n.id] = count
            local stack = { n.id }
            while #stack > 0 do
                local cur = table.remove(stack)
                for _, h in ipairs(g.adj[cur]) do
                    if h.edge.mode ~= "flight" and not grp[h.to] then
                        grp[h.to] = count
                        stack[#stack + 1] = h.to
                    end
                end
            end
        end
    end
    return grp, count
end

function RR.level()
    local lv = UnitLevel and UnitLevel("player")
    if QM.public then
        lv = QM.public(lv)
    end
    if type(lv) == "number" and lv > 0 then
        return lv
    end
    return nil
end

-- Seconds for one hop and the danger penalty on it.
function RR.hopCost(edge, level)
    if edge.mode == "flight" then
        local secs
        local a, b = RR.graph.nodes[edge.a], RR.graph.nodes[edge.b]
        local d = a and b and nav() and nav().yards and nav().yards(a, b)
        -- 0.2.7.24: boarding and the overhead are charged once per chain (RR.flightStart);
        -- the fare is charged per hop.
        if type(d) == "number" then
            secs = RR.FLIGHT_FARE_SECS + d / RR.FLY_YD_PER_SEC
        else
            secs = RR.FLIGHT_FARE_SECS + (edge.fare or 200) * RR.FLY_FARE_SECS
        end
        return secs, 0
    end
    local yd = edge.yd or 0
    local secs = yd * 60 / RR.RUN_YD_PER_MIN
    local pen = 0
    if yd > 0 and level and edge.danger > level + RR.MARGIN then
        pen = RR.DANGER_SECS * (edge.danger - level - RR.MARGIN)
    end
    return secs, pen
end

-- Boarding plus overhead, charged once per chain of consecutive flight hops.
function RR.flightStart()
    return RR.FLY_BOARD_SECS + RR.FLIGHT_OVERHEAD_SECS
end

-- Shortest path by travel time plus danger penalty. level nil means no penalty.
-- Returns { ids, hops, secs, penalty, cost } or nil.
function RR.path(fromId, toId, level)
    local g = RR.ensure()
    if not (g and g.nodes[fromId] and g.nodes[toId]) then
        return nil
    end
    -- States are node plus whether the player is in the air, so a chain of flights pays
    -- boarding and overhead once. Key: id .. "|0" on foot, id .. "|1" in the air.
    local function key(id, air) return id .. (air and "|1" or "|0") end
    local startKey = key(fromId, false)
    local best, prev, via, done = { [startKey] = 0 }, {}, {}, {}
    local endKey
    while true do
        local cur, curCost
        for k, c in pairs(best) do
            if not done[k] and (not curCost or c < curCost or (c == curCost and k < cur)) then
                cur, curCost = k, c
            end
        end
        if not cur then
            return nil
        end
        local curId, airFlag = cur:match("^(.*)|(.)$")
        local air = airFlag == "1"
        if curId == toId then
            endKey = cur
            break
        end
        done[cur] = true
        for _, h in ipairs(g.adj[curId]) do
            local fly = h.edge.mode == "flight"
            if not fly or flightAllowed(h.edge) then
                do
                    local secs, pen = RR.hopCost(h.edge, level)
                    if fly and not air then
                        secs = secs + RR.flightStart()
                    end
                    local nk = key(h.to, fly)
                    if not done[nk] then
                        local c = curCost + secs + pen
                        if best[nk] == nil or c < best[nk] then
                            best[nk], prev[nk], via[nk] = c, cur, h.edge
                        end
                    end
                end
            end
        end
    end
    local ids, hops = { toId }, {}
    local cur = endKey
    while cur ~= startKey do
        local edge = via[cur]
        local pk = prev[cur]
        local _, pair = pk:match("^(.*)|(.)$")
        local wasAir = pair == "1"
        local secs, pen = RR.hopCost(edge, level)
        if edge.mode == "flight" and not wasAir then
            secs = secs + RR.flightStart()
        end
        table.insert(hops, 1, { mode = edge.mode, secs = secs, pen = pen, yd = edge.yd, danger = edge.danger })
        cur = pk
        local pid = cur:match("^(.*)|(.)$")
        table.insert(ids, 1, pid)
    end
    local secs, penalty = 0, 0
    for _, h in ipairs(hops) do
        secs = secs + h.secs
        penalty = penalty + h.pen
    end
    return { ids = ids, hops = hops, secs = secs, penalty = penalty, cost = secs + penalty }
end

-- Nearest node to a point: node, yards.
function RR.snap(p)
    local g = RR.ensure()
    local best, bestD
    for _, n in ipairs(g and g.list or {}) do
        local d = dist(p, n)
        if d and (not bestD or d < bestD) then
            best, bestD = n, d
        end
    end
    return best, bestD
end

-- A plan from the player to a target over the graph, or nil and why.
function RR.plan(here, dest, level)
    if not (here and dest and RR.ensure()) then
        return nil, "no graph"
    end
    local a, ad = RR.snap(here)
    local b, bd = RR.snap(dest)
    if not (a and b) then
        return nil, "no node"
    end
    if ad > RR.MAX_SNAP_YD or bd > RR.MAX_SNAP_YD then
        return nil, "no node near"
    end
    local p = RR.path(a.id, b.id, level)
    if not p then
        return nil, "no route"
    end
    local base = p
    if level then
        base = RR.path(a.id, b.id, nil) or p
    end
    local same = (#base.ids == #p.ids)
    if same then
        for i = 1, #p.ids do
            if p.ids[i] ~= base.ids[i] then
                same = false
                break
            end
        end
    end
    local verified = true
    for _, id in ipairs(p.ids) do
        if not RR.graph.nodes[id].verified then
            verified = false
            break
        end
    end
    p.verified = verified
    p.startYd, p.endYd = ad, bd
    p.saferSecs = 0
    if not same then
        local extra = math.floor(p.secs - base.secs + 0.5)
        if extra > 0 then
            p.saferSecs = extra
        end
    end
    return p
end

-- ------------------------------------------------------------------ the route in use
local function key(e)
    return e and (e.qid or 0) or 0
end

local function enabled()
    local F = QM.NAV and QM.NAV.Flight
    local fac = UnitFactionGroup and UnitFactionGroup("player")
    if QM.public then
        fac = QM.public(fac)
    end
    return fac ~= "Horde" and RR.ensure() ~= nil
end

local function gateFlags(here, e)
    local H = QM.Hero
    if H and H.flagged then
        local ok, r = pcall(H.flagged, here, e.dest, e.qid)
        return ok and r or false
    end
    return false
end

-- The route state for an entry: { use, plan, slot } or nil when nothing can be said.
function RR.get(e, here)
    if not (e and e.dest) then
        return nil
    end
    here = here or (nav() and nav().playerPos and nav().playerPos())
    if not here then
        return RR.cache[key(e)]
    end
    local level = RR.level()
    local s = RR.cache[key(e)]
    if s and s.serial == RR.serial and s.dest == e.dest and s.map == here.map and s.level == level then
        return s
    end
    -- 0.2.7.24: landing at an intermediate stop of a flight chain keeps the chain; only
    -- the final landing (or leaving the chain) rebuilds the route.
    if s and s.use and s.dest == e.dest and s.level == level and RR.inChainMiddle(s, here) then
        s.serial, s.map = RR.serial, here.map
        -- point the slot at the intermediate stop, so the arrow and the wording follow the chain
        local ids = s.plan.ids
        for k = 2, #ids - 1 do
            local n = RR.graph.nodes[ids[k]]
            local d = n and dist(here, n)
            if n and here.map == n.map and d and d <= RR.CHAIN_NEAR_YD and s.plan.hops[k - 1].mode == "flight" and s.plan.hops[k].mode == "flight" then
                s.slot = k
                break
            end
        end
        return s
    end
    s = { serial = RR.serial, dest = e.dest, map = here.map, level = level, use = false, slot = 1 }
    if enabled() and (here.map ~= e.dest.map or gateFlags(here, e)) then
        local plan, why = RR.plan(here, e.dest, level)
        if plan then
            s.use, s.plan = true, plan
        else
            s.why = why
        end
    end
    RR.cache[key(e)] = s
    return s
end

-- True when the player stands at an intermediate landing point of a flight chain of s.
function RR.inChainMiddle(s, here)
    local ids = s.plan and s.plan.ids
    if not (ids and here) then
        return false
    end
    for k = 2, #ids - 1 do
        local before, after = s.plan.hops[k - 1], s.plan.hops[k]
        if before and after and before.mode == "flight" and after.mode == "flight" then
            local n = RR.graph.nodes[ids[k]]
            local d = n and dist(here, n)
            if n and here.map == n.map and d and d <= RR.CHAIN_NEAR_YD then
                return true
            end
        end
    end
    return false
end

local function node(s, slot)
    local id = s.plan.ids[slot]
    return id and RR.graph.nodes[id] or nil
end

-- Move on to the next node once the player is close to the current one. A flight hop is
-- not advanced here: landing on another map rebuilds the route from the landing master.
function RR.advance(e, here)
    local s = RR.get(e, here)
    if not (s and s.use and here) then
        return s
    end
    local ids = s.plan.ids
    local moved = true
    while moved and s.slot <= #ids do
        moved = false
        local cur = node(s, s.slot)
        local hop = s.plan.hops[s.slot]
        if not (hop and hop.mode == "flight") then
            local d = dist(here, cur)
            if d and d <= RR.ADVANCE_YD then
                s.slot, moved = s.slot + 1, true
            end
        end
    end
    return s
end

-- The point the arrow aims at: the next node, then the target itself.
function RR.aimPoint(e, here)
    local s = RR.get(e, here)
    if not (s and s.use) then
        return nil
    end
    return node(s, s.slot) or e.dest
end

-- The mode for the tag: "road" (every node verified), "road_est", "flight", or nil for the
-- straight line (so Hero falls back to the entry's own routeMode).
function RR.modeFor(e)
    local s = RR.get(e)
    if not (s and s.use) then
        return nil
    end
    local hop = s.plan.hops[s.slot]
    if hop and hop.mode == "flight" and s.slot < #s.plan.ids then
        -- 0.2.7.21: while still walking to the departure master, the tag stays the road tag.
        local here = nav() and nav().playerPos and nav().playerPos()
        local dep = node(s, s.slot)
        local d = here and dep and dist(here, dep)
        if not (d and d > RR.ADVANCE_YD) then
            return "flight"
        end
    end
    return s.plan.verified and "road" or "road_est"
end

function RR.saferSecs(e)
    local s = RR.get(e)
    if s and s.use and s.plan.saferSecs >= 10 then
        return s.plan.saferSecs
    end
    return nil
end

-- Compass toward the aim. "here" is never returned: when the player stands on the aim
-- (under 8 yd), the direction to the next point on the route is used, else no compass.
function RR.aimCompass(here, aim, s, e)
    local H = QM.Hero
    if not (H and H.compass and here and aim) then
        return nil
    end
    local c = H.compass(here, aim)
    local d = dist(here, aim)
    if c ~= "here" and not (d and d < 8) then
        return c
    end
    local nxt
    if s and s.plan then
        local ids = s.plan.ids
        if s.slot < #ids then
            nxt = RR.graph.nodes[ids[s.slot + 1]]
        else
            nxt = e and e.dest
        end
    end
    if nxt and nxt ~= aim then
        local c2 = H.compass(here, nxt)
        if c2 and c2 ~= "here" then
            return c2
        end
    end
    return nil
end

-- Numbers for line 2: { mode, yards, compass, minutes, flightText }.
function RR.describe(e, here)
    local mode = RR.modeFor(e)
    if not mode then
        return nil
    end
    local s = RR.get(e, here)
    here = here or nav().playerPos()
    -- 0.2.7.26: step past nodes already reached before reading the aim, so the compass
    -- is not taken to the node the player stands on (which reads "here").
    if here then
        RR.advance(e, here)
        s = RR.get(e, here) or s
    end
    local plan = s.plan
    local ids = plan.ids
    local walkYd, secs = 0, 0
    local cur = node(s, s.slot)
    local aim = cur or e.dest
    local first = dist(here, aim)
    if first then
        walkYd = walkYd + first
        secs = secs + first * 60 / RR.RUN_YD_PER_MIN
    end
    if cur then
        for i = s.slot, #ids - 1 do
            local hop = plan.hops[i]
            secs = secs + hop.secs
            if hop.mode ~= "flight" then
                walkYd = walkYd + (hop.yd or 0)
            end
        end
        local last = RR.graph.nodes[ids[#ids]]
        local tail = dist(last, e.dest)
        if tail then
            walkYd = walkYd + tail
            secs = secs + tail * 60 / RR.RUN_YD_PER_MIN
        end
    end
    local H = QM.Hero
    local out = {
        mode = mode, yards = walkYd, minutes = secs / 60, verified = plan.verified,
        compass = RR.aimCompass(here, aim, s, e),
        saferSecs = RR.saferSecs(e),
    }
    -- 0.2.7.21: when the route still has a flight ahead, the hero goes to the departure
    -- master first: "<Town> flight master . N yd . then fly to <Destination> . ~N min".
    local fi
    if cur then
        for i = s.slot, #ids - 1 do
            if plan.hops[i].mode == "flight" then
                fi = i
                break
            end
        end
    end
    if fi then
        -- 0.2.7.24: consecutive flight hops are one leg; the destination is its last landing.
        local fe = fi
        while fe + 1 <= #ids - 1 and plan.hops[fe + 1].mode == "flight" do
            fe = fe + 1
        end
        local dep, land = RR.graph.nodes[ids[fi]], RR.graph.nodes[ids[fe + 1]]
        local dot = H and H.DOT or " - "
        local yd = dist(here, dep)
        local text = (dep.name or "Flight master")
        if yd then
            text = text .. dot .. (yd < 8 and "right here" or ((H and H.groupYards and H.groupYards(yd) or tostring(math.floor(yd + 0.5))) .. " yd"))
        end
        local destName = land and (land.name or ""):gsub(" flight master$", "") or ""
        -- every node in the chain must be learned for the "(if known)" to go.
        local known = true
        for i = fi + 1, fe + 1 do
            if RR.taxiState(ids[i]) ~= "learned" then
                known = false
                break
            end
        end
        text = text .. dot .. "then fly to " .. destName .. (known and "" or " (if known)")
        local flySecs = 0
        for i = fi, fe do
            flySecs = flySecs + plan.hops[i].secs
        end
        text = text .. dot .. "~" .. math.max(1, math.floor(flySecs / 60 + 0.5)) .. " min"
        out.flightText = text
        out.flight = true
    end
    return out
end

-- ------------------------------------------------------------------ refresh
-- Zone changes and the timer make every cached route stale; the next ask rebuilds it.
function RR.invalidate()
    RR.serial = RR.serial + 1
end

function RR.watch(on)
    if on then
        if RR.timer or not (C_Timer and C_Timer.NewTicker) then
            return
        end
        RR.timer = C_Timer.NewTicker(RR.RECALC_SECS, function()
            RR.invalidate()
        end)
    elseif RR.timer then
        RR.timer:Cancel()
        RR.timer = nil
    end
end

-- ------------------------------------------------------------------ in flight (0.2.7.25)
-- While the player is on a taxi flight the hero says "Flying to <Destination> . ~N min left".
-- The destination comes from the flight map choice (TakeTaxiNode), else from the planned
-- chain's final stop. Landing is when the player is no longer on the taxi.
RR.air = { flying = false, dest = nil, started = nil, picked = nil, wasOnTaxi = false }

local function now()
    return GetTime and GetTime() or 0
end

function RR.onTaxi()
    if not UnitOnTaxi then
        return false
    end
    local v = UnitOnTaxi("player")
    if QM.public then
        v = QM.public(v)
    end
    return v and true or false
end

-- The town part of a taxi node name: "Thelsamar, Loch Modan" -> "Thelsamar".
local function taxiTown(name)
    if type(name) ~= "string" or name == "" then
        return nil
    end
    return (name:match("^%s*(.-)%s*,") or name:match("^%s*(.-)%s*$"))
end

-- Called after TakeTaxiNode(slot): remember the chosen stop.
function RR.noteTaxiChoice(slot)
    local nm = TaxiNodeName and TaxiNodeName(slot)
    if QM.public then
        nm = QM.public(nm)
    end
    RR.air.picked = taxiTown(nm)
    RR.air.pickedAt = now()
end

-- The planned chain that starts at or after the current slot: final stop name and seconds.
function RR.plannedChain(e, here)
    local s = RR.get(e, here)
    if not (s and s.use) then
        return nil
    end
    local ids, hops = s.plan.ids, s.plan.hops
    local fi
    for i = math.max(1, s.slot - 1), #ids - 1 do
        if hops[i] and hops[i].mode == "flight" then
            fi = i
            break
        end
    end
    if not fi then
        return nil
    end
    local fe = fi
    while fe + 1 <= #ids - 1 and hops[fe + 1].mode == "flight" do
        fe = fe + 1
    end
    local secs = 0
    for i = fi, fe do
        secs = secs + hops[i].secs
    end
    local land = RR.graph.nodes[ids[fe + 1]]
    return { dest = land and (land.name or ""):gsub(" flight master$", "") or nil, secs = secs }
end

-- Check the taxi state. Returns true when the flying state changed.
function RR.checkFlight(e, here)
    local on = RR.onTaxi()
    local a = RR.air
    local changed = false
    if on and not a.flying then
        a.flying, a.started = true, now()
        local chain = RR.plannedChain(e, here)
        a.secs = chain and chain.secs or nil
        a.planned = chain and chain.dest or nil
        -- a choice made in the last two minutes is this flight's destination
        if a.picked and a.pickedAt and now() - a.pickedAt <= 120 then
            a.dest = a.picked
        else
            a.dest = a.planned
        end
        changed = true
    elseif not on and a.flying then
        a.flying, a.dest, a.picked, a.started = false, nil, nil, nil
        RR.invalidate()
        changed = true
    end
    a.wasOnTaxi = on
    return changed
end

function RR.flying()
    return RR.air.flying
end

-- Minutes left text: "~N min left", never below "<1 min left".
function RR.leftText(secs)
    if type(secs) ~= "number" or secs < 60 then
        return "<1 min left"
    end
    return "~" .. math.floor(secs / 60 + 0.5) .. " min left"
end

-- 0.2.7.31: where the flight is headed, as a map point, for the hero arrow. The chosen
-- (or planned) stop name is matched to a flight master node of the road graph.
-- Returns nil when the destination is not known.
function RR.flightDestPoint()
    local a = RR.air
    if not a.flying then
        return nil
    end
    local name = a.dest or a.planned
    if type(name) ~= "string" or name == "" then
        return nil
    end
    local town = lower((name:match("^[^,]+") or name):gsub("^%s+", ""):gsub("%s+$", ""))
    local g = RR.ensure()
    if not (g and g.list) then
        return nil
    end
    for _, n in ipairs(g.list) do
        if n.type == "fp" and type(n.name) == "string" then
            local nt = lower((n.name:gsub(" flight master$", "")))
            if nt == town then
                return { map = n.map, x = n.x, y = n.y }
            end
        end
    end
    return nil
end

-- The in-flight lines, or nil when not flying.
-- nextText is the "Then:" text of the hero (the step after landing).
function RR.flightView(e, here, nextText, action, place)
    if not RR.air.flying then
        return nil
    end
    local H = QM.Hero
    local dot = H and H.DOT or " - "
    local dest = RR.air.dest or RR.air.planned or "your stop"
    local left = RR.air.secs and (RR.air.secs - (now() - (RR.air.started or now()))) or nil
    -- 0.2.7.31: the hero title while flying is "Flight time: <1 min" / "Flight time: 3 min",
    -- or "Flight time: unknown" when the remaining time is not known.
    local timeText = "unknown"
    if type(left) == "number" then
        if left < 60 then
            timeText = "<1 min"
        else
            timeText = math.floor(left / 60 + 0.5) .. " min"
        end
    end
    local thenText = nextText
    if not thenText or thenText == "" then
        thenText = "Then: " .. tostring(action or "")
        if place and place ~= "" then
            thenText = thenText .. dot .. place
        end
    end
    return {
        line1 = "Flight time: " .. timeText,
        line2 = "|cff" .. ((H and H.DIM) or "66707b") .. thenText .. "|r",
    }
end

if CreateFrame then
    RR.ev = CreateFrame("Frame")
    RR.ev:RegisterEvent("TAXIMAP_OPENED")
    RR.ev:RegisterEvent("PLAYER_LOGIN")
    RR.ev:RegisterEvent("PLAYER_ENTERING_WORLD")
    RR.ev:RegisterEvent("PLAYER_CONTROL_LOST")
    RR.ev:RegisterEvent("PLAYER_CONTROL_GAINED")
    RR.ev:SetScript("OnEvent", function(_, ev)
        if ev == "TAXIMAP_OPENED" or ev == "PLAYER_LOGIN" or ev == "PLAYER_ENTERING_WORLD" then
            pcall(RR.recordTaxi)
        else
            -- takeoff or landing: the next hero paint reads the taxi state
            RR.controlEvent = ev
        end
    end)
end
if hooksecurefunc then
    pcall(hooksecurefunc, "TakeTaxiNode", function(slot)
        pcall(RR.noteTaxiChoice, slot)
    end)
end

-- The hook Hero.lua asks for the route tag.
local N = nav()
if N then
    N.routeMode = function(e)
        return RR.modeFor(e)
    end
end
