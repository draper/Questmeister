-- Road routes (0.2.7.20): graph load, paths, the flight leg, danger, tags, node advance, no route.
-- Usage: lua5.1 tools/test_road_route.lua <repo>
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

local QM = {}
local here = { map = 1429, x = 0.42, y = 0.50 }
local flagged = false
local level = 60
local faction = "Alliance"
QM.NAV = {
    yards = function(a, b)
        if a and b and a.map == b.map then
            return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) * 2000
        end
        return nil
    end,
    playerPos = function() return here end,
}
QM.Hero = {
    DOT = " \194\183 ",
    flagged = function() return flagged end,
    compass = function() return "N" end,
}
QM.public = function(v) return v end
UnitLevel = function() return level end
UnitFactionGroup = function() return faction end
local tickers = {}
C_Timer = { NewTicker = function(secs, fn)
    local t = { secs = secs, fn = fn, cancelled = false }
    t.Cancel = function(self) self.cancelled = true end
    tickers[#tickers + 1] = t
    return t
end }

local chunk, err = loadfile(REPO .. "/Questmeister/RoadGraphData.lua")
if not chunk then error("RoadGraphData.lua: " .. tostring(err)) end
chunk("Questmeister", QM)
chunk, err = loadfile(REPO .. "/Questmeister/RoadRoute.lua")
if not chunk then error("RoadRoute.lua: " .. tostring(err)) end
chunk("Questmeister", QM)
local RR = QM.RoadRoute

local function pt(id)
    local n = RR.graph.nodes[id]
    return { map = n.map, x = n.x, y = n.y }
end
local function entry(qid, dest) return { qid = qid, title = "T", dest = dest, lane = "quest" } end
local function has(ids, id)
    for _, v in ipairs(ids) do if v == id then return true end end
    return false
end
local function hasMode(p, m)
    for _, h in ipairs(p.hops) do if h.mode == m then return true end end
    return false
end

-- ------------------------------------------------------------ graph load
local g = RR.ensure()
ok(g ~= nil, "the graph loads from the data file")
local nn, verified, maps = 0, 0, {}
local mapCount = 0
for _, n in ipairs(g.list) do
    nn = nn + 1
    if n.verified then verified = verified + 1 end
    if not maps[n.map] then maps[n.map] = true; mapCount = mapCount + 1 end
end
ok(nn == 200, "200 nodes (" .. nn .. ")")
ok(g.edges == 217, "217 edges (" .. g.edges .. ")")
ok(verified == 49, "49 verified nodes (" .. verified .. ")")
ok(mapCount == 12, "12 maps (" .. mapCount .. ")")
ok(g.nodes.SW_FP.name == "Stormw\105nd flight master", "the escaped spelling of the capital loads")
ok(math.abs(g.nodes.WET_MENETHIL_FP.x - 0.095) < 1e-9 and g.nodes.WET_MENETHIL_FP.map == 1437, "node positions become map fractions")
local grp, groups = RR.footGroups()
ok(groups == 2, "two foot groups (" .. groups .. ")")
ok(grp.WET_MENETHIL == grp.LOC_THELSAMAR and grp.WET_MENETHIL == grp.ARA_REFUGE and grp.WET_MENETHIL == grp.IF_FP and grp.WET_MENETHIL == grp.BAD_RYEDOL, "north group: Wetlands, Loch Modan, Arathi, Badlands, Ironforge")
ok(grp.ELW_GOLDSHIRE == grp.RED_LAKESHIRE and grp.ELW_GOLDSHIRE == grp.DUS_DARKSHIRE and grp.ELW_GOLDSHIRE == grp.WES_SENTINEL and grp.ELW_GOLDSHIRE == grp.SW_FP, "south group: Elwynn, Redridge, Duskwood, Westfall, capital")
ok(grp.WET_MENETHIL ~= grp.ELW_GOLDSHIRE, "the groups are different")
ok(g.nodes.SW_ELW_BORDER ~= nil and g.nodes.SW_ELW_BORDER.map == 1453, "the new city gate node is in the capital")
local cityLinked = false
for _, h in ipairs(g.adj.SW_ELW_BORDER or {}) do
    if h.to == "SW_FP" and h.edge.yd == 135 then cityLinked = true end
end
ok(cityLinked, "the city gate joins the capital flight master with 135 yd")
local dus = 0
for _, id in ipairs({ "DUS_S_ROAD_1", "DUS_S_ROAD_2", "DUS_S_ROAD_3", "DUS_S_ROAD_4", "DUS_S_ROAD_5", "DUS_SW_ROAD_1", "DUS_SW_ROAD_2", "DUS_SW_ROAD_3", "DUS_SW_ROAD_4", "DUS_SW_ROAD_5" }) do
    if g.nodes[id] and g.nodes[id].verified then dus = dus + 1 end
end
ok(dus == 10, "the 10 new Duskwood nodes are verified (" .. dus .. ")")
local flightsJoin = false
for _, list in pairs(g.adj) do
    for _, h in ipairs(list) do
        if h.edge.mode == "flight" and grp[h.edge.a] ~= grp[h.edge.b] then flightsJoin = true end
    end
end
ok(flightsJoin, "only flights join the two groups")

-- ------------------------------------------------------------ a path on each foot group
local p1 = RR.path("WET_C_JCT", "WET_DUN_MODR", 60)
ok(p1 and table.concat(p1.ids, ">") == "WET_C_JCT>WET_N_ROAD_1>WET_N_ROAD_2>WET_DUN_MODR" and not hasMode(p1, "flight"), "north group: Wetlands crossroads to Dun Modr on foot")
local expect = (341 + 276 + 276) * 60 / 450
ok(p1 and math.abs(p1.secs - expect) < 0.01, "walking time is yards at the run speed (" .. tostring(p1 and p1.secs) .. ")")
local p2 = RR.path("ELW_GOLDSHIRE", "ELW_EASTVALE", 60)
ok(p2 and table.concat(p2.ids, ">") == "ELW_GOLDSHIRE>ELW_E_ROAD_1>ELW_E_ROAD_2>ELW_E_ROAD_3>ELW_E_BRIDGE>ELW_E_JCT>ELW_EASTVALE" and not hasMode(p2, "flight"), "south group: Goldshire to Eastvale on foot")
local p3 = RR.path("LOC_THELSAMAR", "BAD_RYEDOL", 60)
ok(p3 and has(p3.ids, "LOC_BAD_BORDER") and has(p3.ids, "BAD_LOC_BORDER") and not hasMode(p3, "flight"), "a route crosses a map border on foot")

-- ------------------------------------------------------------ north to south by flight
local ns = RR.path("WET_MENETHIL", "ELW_GOLDSHIRE", 60)
ok(ns ~= nil and hasMode(ns, "flight"), "north to south needs a flight leg")
local flights = 0
for _, h in ipairs(ns.hops) do if h.mode == "flight" then flights = flights + 1 end end
ok(flights >= 1 and has(ns.ids, "IF_FP") and has(ns.ids, "SW_FP"), "the leg goes through the Ironforge and capital masters")
local crossed = false
for i, h in ipairs(ns.hops) do
    if grp[ns.ids[i]] ~= grp[ns.ids[i + 1]] then crossed = (h.mode == "flight") end
end
ok(crossed, "the group change happens on a flight hop")
ok(ns.hops[1].mode ~= "flight" or has(ns.ids, "WET_MENETHIL_FP"), "the route walks to a master before flying")
local back = RR.path("ELW_GOLDSHIRE", "WET_MENETHIL", 60)
ok(back and hasMode(back, "flight"), "south to north needs a flight leg too")

-- ------------------------------------------------------------ danger
-- A road hop with a mob level far above the character costs extra; not when the character is higher.
local hi = RR.path("BAD_LOTWIL", "BAD_RYEDOL", 60)
ok(hi and hi.penalty == 0, "a level 60 character pays no danger penalty on a high road")
local lo = RR.path("BAD_LOTWIL", "BAD_RYEDOL", 20)
local want = 0
for _, h in ipairs(lo.hops) do
    if h.danger > 23 then want = want + RR.DANGER_SECS * (h.danger - 23) end
end
ok(lo.penalty == want and want > 0, "a level 20 character pays " .. RR.DANGER_SECS .. " s per level over level + 3 (" .. lo.penalty .. ")")
local edge = { mode = "road", yd = 450, danger = 33 }
local s0, pen0 = RR.hopCost(edge, 30)
local s1, pen1 = RR.hopCost(edge, 29)
local s2, pen2 = RR.hopCost(edge, 20)
ok(pen0 == 0 and pen1 == RR.DANGER_SECS * 1 and pen2 == RR.DANGER_SECS * 10, "no penalty at level + 3, then one step per level over")
ok(s0 == 60, "450 yards take 60 seconds")
ok(select(2, RR.hopCost({ mode = "flight", fare = 100, danger = 0 }, 1)) == 0, "a flight carries no danger")
ok(select(2, RR.hopCost({ mode = "border", yd = 0, danger = 60 }, 1)) == 0, "a border step of 0 yards carries no danger")

-- A small graph: a short dangerous road and a longer safe one.
local savedGraph = RR.graph
RR.load({
    A = { name = "A", map = 5, x = 10, y = 10, type = "town", verified = true },
    B = { name = "B", map = 5, x = 50, y = 10, type = "town", verified = true },
    C = { name = "C", map = 5, x = 30, y = 40, type = "junction", verified = true },
}, {
    { a = "A", b = "B", mode = "road", yd = 800, danger = 30 },
    { a = "A", b = "C", mode = "road", yd = 700, danger = 10 },
    { a = "C", b = "B", mode = "road", yd = 700, danger = 10 },
})
local fast = RR.path("A", "B", 60)
ok(table.concat(fast.ids, ">") == "A>B", "a level 60 character takes the short road")
local safe = RR.path("A", "B", 10)
ok(table.concat(safe.ids, ">") == "A>C>B", "a low level character detours by the safe road")
ok(safe.penalty == 0 and safe.secs > fast.secs, "the detour costs time, not danger")
local pl = RR.plan({ map = 5, x = 0.10, y = 0.10 }, { map = 5, x = 0.50, y = 0.10 }, 10)
ok(pl and pl.saferSecs == math.floor((1400 - 800) * 60 / 450 + 0.5), "the plan reports the extra seconds of the safer road (" .. tostring(pl and pl.saferSecs) .. ")")
local pl2 = RR.plan({ map = 5, x = 0.10, y = 0.10 }, { map = 5, x = 0.50, y = 0.10 }, 60)
ok(pl2 and pl2.saferSecs == 0, "no extra seconds when the short road is taken")
RR.graph = savedGraph
RR.cache = {}
RR.serial = RR.serial + 1

-- ------------------------------------------------------------ est versus verified, mode choice
level = 60
flagged = false
here = { map = 1429, x = 0.42, y = 0.50 }
local nearby = entry(1, { map = 1429, x = 0.50, y = 0.40 })
ok(RR.modeFor(nearby) == nil, "the straight line stays the default (no mode when the gate is clear and the map is the same)")
flagged = true
RR.invalidate()
local estMode = RR.modeFor(nearby)
ok(estMode == "road_est", "a flagged line uses the road; an unverified node makes it an estimate (" .. tostring(estMode) .. ")")
local ps = RR.get(nearby).plan
ok(ps and not ps.verified, "the plan is flagged unverified")
-- every node verified: the Menethil master to the inn
here = pt("WET_MENETHIL_FP")
local inn = entry(2, pt("WET_MENETHIL"))
RR.invalidate()
ok(RR.modeFor(inn) == "road", "plain 'road' when every node on the route is verified")
ok(RR.get(inn).plan.verified, "verified plan")
-- the same walk to a bend that is unverified
local bend = entry(3, pt("WET_MENETHIL_GATE"))
RR.invalidate()
ok(RR.modeFor(bend) == "road_est", "an estimated node anywhere on the route gives the est. tag")
flagged = false
here = { map = 1429, x = 0.42, y = 0.50 }
-- another map
local other = entry(4, pt("WES_SENTINEL"))
RR.invalidate()
ok(RR.modeFor(other) ~= nil, "a target on another map uses the road route")
ok(table.concat(RR.get(other).plan.ids, ">"):match("ELW_WES_BORDER>WES_ELW_BORDER") ~= nil, "the road crosses at the Elwynn and Westfall border (" .. table.concat(RR.get(other).plan.ids, ">") .. ")")
-- 0.2.7.23: walking wins near-ties, long trips still fly
ok(RR.FLIGHT_OVERHEAD_SECS == 30 and RR.FLIGHT_FARE_SECS == 10, "flight overhead 30 s and fare cost 10 s per leg are named constants")
local gs = RR.path("ELW_GOLDSHIRE", "WES_SENTINEL", 60)
ok(gs and not hasMode(gs, "flight") and has(gs.ids, "ELW_WES_BORDER"), "Goldshire to Sentinel Hill walks the west road (" .. table.concat(gs.ids, ">") .. ")")
local dm = RR.path("DUS_DARKSHIRE", "WET_MENETHIL", 60)
ok(dm and hasMode(dm, "flight"), "a long trip, Duskwood to Menethil, still flies (" .. table.concat(dm.ids, ">") .. ")")
local one = { mode = "flight", a = "SW_FP", b = "WES_SENTINEL_FP", fare = 110 }
local base = RR.hopCost(one)
RR.FLIGHT_OVERHEAD_SECS, RR.FLIGHT_FARE_SECS = 0, 0
local plain = RR.hopCost(one)
RR.FLIGHT_OVERHEAD_SECS, RR.FLIGHT_FARE_SECS = 30, 10
ok(math.abs(base - plain - 10) < 0.001, "each flight hop carries the 10 s fare, not boarding or overhead (" .. tostring(base - plain) .. ")")
-- a flight as the next step
here = pt("WET_MENETHIL_FP")
local south = entry(5, pt("ELW_GOLDSHIRE"))
RR.invalidate()
ok(RR.modeFor(south) == "flight", "the next step is a flight leg: via flight")
local d = RR.describe(south, here)
ok(d and d.mode == "flight" and d.flightText and d.flightText:match("^Menethil Harbor flight master") and d.flightText:match("then fly to Stormw\105nd %(if known%)"), "describe gives the flight master text (" .. tostring(d and d.flightText) .. ")")
RR.invalidate()
ok(RR.aimPoint(south, here).map == 1437, "the arrow aims at the master before the flight")

-- ------------------------------------------------------------ node advance
flagged = true
level = 60
here = pt("ELW_GOLDSHIRE")
local walk = entry(6, pt("ELW_EASTVALE"))
RR.invalidate()
local s = RR.get(walk)
ok(s.use and s.plan.ids[1] == "ELW_GOLDSHIRE" and s.slot == 1, "the route starts at the node nearest the player")
local a1 = RR.advance(walk, here)
ok(a1.slot == 2, "within 25 yd of the first node: on to the next")
local aim = RR.aimPoint(walk, here)
ok(aim.x == RR.graph.nodes.ELW_E_ROAD_1.x and aim.y == RR.graph.nodes.ELW_E_ROAD_1.y, "the arrow aims at the next node")
here = { map = 1429, x = RR.graph.nodes.ELW_E_ROAD_1.x + 0.02, y = RR.graph.nodes.ELW_E_ROAD_1.y }
RR.advance(walk, here)
ok(RR.get(walk).slot == 2, "40 yd away: still on the same node")
here = { map = 1429, x = RR.graph.nodes.ELW_E_ROAD_1.x + 0.0120, y = RR.graph.nodes.ELW_E_ROAD_1.y }
RR.advance(walk, here)
ok(RR.get(walk).slot == 3, "24 yd away: advance")
for _, id in ipairs({ "ELW_E_ROAD_2", "ELW_E_ROAD_3", "ELW_E_BRIDGE", "ELW_E_JCT", "ELW_EASTVALE" }) do
    here = pt(id)
    RR.advance(walk, here)
end
ok(RR.get(walk).slot == #RR.get(walk).plan.ids + 1, "past the last node the arrow aims at the target")
local fin = RR.aimPoint(walk, here)
ok(fin == walk.dest, "aim is the target itself after the last node")
-- flight advance: on the landing map
here = pt("WET_MENETHIL_FP")
RR.invalidate()
RR.advance(south, here)
ok(RR.get(south).slot == 1, "standing at the master does not skip the flight")
ok(RR.get(south).plan.hops[1].mode == "flight", "at the master the next hop is the flight")
here = pt("IF_FP")
RR.advance(south, here)
ok(RR.get(south).plan.ids[1] == "WET_MENETHIL_FP" and RR.inChainMiddle(RR.get(south), here), "landing at an intermediate stop keeps the chain")
here = pt("SW_FP")
RR.advance(south, here)
ok(RR.get(south).plan.ids[1] == "SW_FP" and RR.get(south).map == 1453, "landing at the final stop rebuilds the route from there")

-- ------------------------------------------------------------ recompute
local before = RR.serial
RR.invalidate()
ok(RR.serial == before + 1, "invalidate makes routes stale")
RR.watch(true)
ok(#tickers == 1 and tickers[1].secs == RR.RECALC_SECS and not tickers[1].cancelled, "a C_Timer ticker recomputes every " .. RR.RECALC_SECS .. " s")
RR.watch(true)
ok(#tickers == 1, "a second start adds no ticker")
local ser = RR.serial
tickers[1].fn()
ok(RR.serial == ser + 1, "each tick makes the routes stale")
RR.watch(false)
ok(tickers[1].cancelled, "the ticker is cancelled when the tracker closes")
local sIn = RR.get(walk)
RR.get(walk)
ok(RR.get(walk) == RR.get(walk), "the route is cached between ticks")
here = { map = 1431, x = 0.5, y = 0.5 }
ok(RR.get(walk) ~= sIn, "a zone change rebuilds it")

-- ------------------------------------------------------------ no route
here = { map = 1429, x = 0.42, y = 0.50 }
flagged = true
local nowhere = entry(7, { map = 1600, x = 0.5, y = 0.5 })
RR.invalidate()
ok(RR.modeFor(nowhere) == nil and RR.get(nowhere).use == false, "no node near the target: no road route, the straight line stays")
ok(RR.aimPoint(nowhere) == nil and RR.describe(nowhere) == nil, "no aim point and no numbers without a route")
here = { map = 1700, x = 0.5, y = 0.5 }
RR.invalidate()
ok(RR.modeFor(walk) == nil, "no node near the player: no road route")
here = { map = 1429, x = 0.42, y = 0.50 }
faction = "Horde"
RR.invalidate()
ok(RR.modeFor(nearby) == nil, "the Alliance graph is not used for a Horde character")
faction = "Alliance"
RR.invalidate()
ok(RR.modeFor(nearby) ~= nil, "an Alliance character uses it")
flagged = false
ok(RR.modeFor(entry(8, nil)) == nil, "an entry with no target has no route")


-- ------------------------------------------------------------ 0.2.7.21: flight knowledge and wording
local savedName, savedRealm = UnitName, GetRealmName
UnitName = function() return "Knore" end
GetRealmName = function() return "Forever" end
QUESTMEISTER_DB = nil
flagged = false
level = 60
here = pt("WET_MENETHIL")
local trip = entry(40, pt("ELW_GOLDSHIRE"))
local D = " \194\183 "

-- state 1: no cache yet
RR.invalidate()
local p0 = RR.get(trip).plan
ok(RR.knownTaxi() == nil, "state 1: no cache for this character yet")
ok(p0 and hasMode(p0, "flight"), "state 1: flight legs are kept")
local d0 = RR.describe(trip, here)
ok(d0 and d0.flightText == "Menethil Harbor flight master" .. D .. "35 yd" .. D .. "then fly to Stormw\105nd (if known)" .. D .. "~4 min", "state 1: master, yards to it, then fly to the destination (if known), ~N min (" .. tostring(d0 and d0.flightText) .. ")")
ok(d0 and d0.mode ~= "flight" and d0.mode:match("^road"), "state 1: the tag keeps its road mode while walking to the master (" .. tostring(d0 and d0.mode) .. ")")
ok(RR.taxiState("LOC_THELSAMAR_FP") == "unconfirmed", "state 1: every flight is unconfirmed")

-- the taxi map opens: Menethil, Ironforge and the capital learned, Thelsamar not
local taxi = { { "Menethil Harbor, Wetlands", "CURRENT" }, { "Ironforge, Dun Morogh", "REACHABLE" }, { "Stormw\105nd, Elwynn", "REACHABLE" }, { "Thelsamar, Loch Modan", "UNREACHABLE" } }
NumTaxiNodes = function() return #taxi end
TaxiNodeGetType = function(i) return taxi[i][2] end
TaxiNodeName = function(i) return taxi[i][1] end
ok(RR.recordTaxi() == true, "TAXIMAP_OPENED saves the learned nodes")
ok(type(QUESTMEISTER_DB.roadTaxi["Knore-Forever"]) == "table", "the cache is per character (name and realm)")

-- state 2: learned
RR.invalidate()
ok(RR.taxiState("WET_MENETHIL_FP") == "learned" and RR.taxiState("IF_FP") == "learned" and RR.taxiState("SW_FP") == "learned", "state 2: learned nodes are recognised by name")
ok(RR.taxiState("LOC_THELSAMAR_FP") == "unlearned", "state 2: a node marked UNREACHABLE is not learned")
local p2 = RR.get(trip).plan
ok(p2 and hasMode(p2, "flight") and not has(p2.ids, "LOC_THELSAMAR_FP"), "state 2: the route flies, and not through the unlearned node")
ok(has(p2.ids, "IF_FP") and has(p2.ids, "SW_FP"), "state 2: it flies through Ironforge and the capital")
local d2 = RR.describe(trip, here)
ok(d2 and d2.flightText:match("then fly to Stormw\105nd" .. D) and not d2.flightText:match("%(if known%)"), "state 2: a learned destination drops '(if known)' (" .. tostring(d2 and d2.flightText) .. ")")

-- state 3: unlearned dropped
taxi = { { "Menethil Harbor, Wetlands", "CURRENT" } }
ok(RR.recordTaxi() == true, "state 3: the cache now lists only Menethil")
RR.invalidate()
local s3 = RR.get(trip)
ok(not (s3.plan and hasMode(s3.plan, "flight")), "state 3: no flight to an unlearned node is used")
ok(RR.taxiState("IF_FP") == "unlearned", "state 3: Ironforge is unlearned")

-- another character has no cache: back to state 1
UnitName = function() return "Prissy" end
RR.invalidate()
ok(RR.knownTaxi() == nil and hasMode(RR.get(trip).plan, "flight"), "another character without a cache keeps flights")
ok(RR.describe(trip, here).flightText:match("%(if known%)"), "another character without a cache sees '(if known)'")
UnitName = savedName
GetRealmName = savedRealm
QUESTMEISTER_DB = nil
RR.invalidate()

-- ------------------------------------------------------------ 0.2.7.24: flight chains
UnitName = function() return "Knore" end
GetRealmName = function() return "Forever" end
QUESTMEISTER_DB = nil
level = 60
flagged = false

-- cost: boarding and overhead once per chain, fare per hop
local chain = RR.path("WET_MENETHIL_FP", "SW_FP", 60)
ok(table.concat(chain.ids, ">") == "WET_MENETHIL_FP>LOC_THELSAMAR_FP>IF_FP>SW_FP", "Menethil to the south chains via Thelsamar and Ironforge (" .. table.concat(chain.ids, ">") .. ")")
local fh = {}
for _, h in ipairs(chain.hops) do if h.mode == "flight" then fh[#fh + 1] = h end end
ok(#fh == 3, "the chain has 3 flight hops (" .. #fh .. ")")
local start = RR.flightStart()
ok(start == 60, "boarding 30 s plus overhead 30 s")
local function hopSecsNoStart(edge) return RR.hopCost(edge) end
local e1 = { mode = "flight", a = "WET_MENETHIL_FP", b = "LOC_THELSAMAR_FP", fare = 110 }
ok(math.abs(fh[1].secs - (hopSecsNoStart(e1) + start)) < 0.001, "the first takeoff pays boarding and overhead once")
local e2 = { mode = "flight", a = "LOC_THELSAMAR_FP", b = "IF_FP", fare = 110 }
ok(math.abs(fh[2].secs - hopSecsNoStart(e2)) < 0.001, "a connecting hop pays no boarding or overhead (" .. fh[2].secs .. ")")
local savedFare = RR.FLIGHT_FARE_SECS
RR.FLIGHT_FARE_SECS = 0
local noFare = RR.path("WET_MENETHIL_FP", "SW_FP", 60)
RR.FLIGHT_FARE_SECS = savedFare
ok(math.abs(chain.secs - noFare.secs - 3 * savedFare) < 0.001, "the fare is charged per hop: 3 hops, 3 fares (" .. (chain.secs - noFare.secs) .. ")")
local savedOver = RR.FLIGHT_OVERHEAD_SECS
RR.FLIGHT_OVERHEAD_SECS = 0
local noOver = RR.path("WET_MENETHIL_FP", "SW_FP", 60)
RR.FLIGHT_OVERHEAD_SECS = savedOver
ok(math.abs(chain.secs - noOver.secs - savedOver) < 0.001, "the overhead is charged once for the whole chain (" .. (chain.secs - noOver.secs) .. ")")

-- knowledge across the chain
here = pt("WET_MENETHIL_FP")
local south2 = entry(50, pt("ELW_GOLDSHIRE"))
RR.invalidate()
ok(RR.describe(south2, here).flightText:match("then fly to Stormw\105nd %(if known%)") ~= nil, "no cache: the chain reads 'then fly to <final> (if known)' (" .. RR.describe(south2, here).flightText .. ")")
local taxi = { { "Menethil Harbor, Wetlands", "CURRENT" }, { "Thelsamar, Loch Modan", "REACHABLE" }, { "Ironforge, Dun Morogh", "REACHABLE" }, { "Stormw\105nd, Elwynn", "REACHABLE" } }
NumTaxiNodes = function() return #taxi end
TaxiNodeGetType = function(i) return taxi[i][2] end
TaxiNodeName = function(i) return taxi[i][1] end
RR.recordTaxi()
RR.invalidate()
local dAll = RR.describe(south2, here)
ok(dAll.flightText:match("then fly to Stormw\105nd \194\183") and not dAll.flightText:match("%(if known%)"), "every node in the chain learned: no '(if known)' (" .. dAll.flightText .. ")")
taxi = { { "Menethil Harbor, Wetlands", "CURRENT" }, { "Ironforge, Dun Morogh", "REACHABLE" }, { "Stormw\105nd, Elwynn", "REACHABLE" }, { "Thelsamar, Loch Modan", "UNREACHABLE" } }
RR.recordTaxi()
RR.invalidate()
local pMid = RR.get(south2).plan
ok(pMid and not has(pMid.ids, "LOC_THELSAMAR_FP"), "an unlearned intermediate node is not used in the chain (" .. (pMid and table.concat(pMid.ids, ">") or "none") .. ")")
local dMid = RR.describe(south2, here)
ok(dMid and not dMid.flightText:match("%(if known%)"), "the remaining chain uses only learned nodes, so no '(if known)' (" .. tostring(dMid and dMid.flightText) .. ")")
QUESTMEISTER_DB = nil
RR.invalidate()

-- node advance through a chain
here = pt("WET_MENETHIL_FP")
RR.invalidate()
RR.advance(south2, here)
local first = RR.get(south2).plan.ids[1]
here = pt("LOC_THELSAMAR_FP")
RR.advance(south2, here)
ok(RR.get(south2).plan.ids[1] == first and RR.get(south2).slot == 2, "at Thelsamar, an intermediate landing, the chain is kept and the slot is there")
ok(RR.describe(south2, here).flightText:match("^Thelsamar flight master") and RR.describe(south2, here).flightText:match("then fly to Stormw\105nd"), "at the intermediate stop the wording names it and the final destination (" .. RR.describe(south2, here).flightText .. ")")
here = pt("IF_FP")
RR.advance(south2, here)
ok(RR.get(south2).plan.ids[1] == first and RR.get(south2).slot == 3, "at Ironforge, the next intermediate landing, the chain is still kept")
here = pt("SW_FP")
RR.advance(south2, here)
ok(RR.get(south2).plan.ids[1] == "SW_FP", "landing at the final stop rebuilds the route from there")
RR.invalidate()

-- ------------------------------------------------------------ source rules
local src = io.open(REPO .. "/Questmeister/RoadRoute.lua"):read("*a")
ok(not src:match("OnUpdate"), "no OnUpdate in the road route code")
ok(not src:match("WorldMap"), "never opens the world map")
ok(not src:lower():match("shortest" .. "path"), "no outside router code")


-- Flight points per character and per continent: opening the flight map on one continent keeps
-- the other continent's known points.
do
    QUESTMEISTER_DB = { roadTaxi = { ["Knore-Forever"] = { known = { ["Ratchet, The Barrens"] = true, Ratchet = true,
        ["Auberdine, Darkshore"] = true }, where = { ["Ratchet, The Barrens"] = 1414, Ratchet = 1414, ["Auberdine, Darkshore"] = 1414 }, v = 2 } } }
    C_Map = { GetBestMapForUnit = function() return 1433 end,
              GetMapInfo = function(m) return { parentMapID = (m == 1433) and 1415 or 0 } end }
    taxi = { { "Menethil Harbor, Wetlands", "CURRENT" }, { "Ironforge, Dun Morogh", "REACHABLE" } }
    NumTaxiNodes = function() return #taxi end
    TaxiNodeGetType = function(i) return taxi[i][2] end
    TaxiNodeName = function(i) return taxi[i][1] end
    RR.recordTaxi()
    local k = RR.knownTaxi() or {}
    ok(k["Ratchet"] and k["Auberdine, Darkshore"], "Kalimdor flight points survive an Eastern Kingdoms flight map")
    ok(k["Ironforge, Dun Morogh"] and k["Menethil Harbor, Wetlands"], "the open map's known points are saved")
    C_TaxiMap = { GetTaxiNodesForMap = function(map)
        if map == 1414 then return { { name = "Theramore Isle, Dustwallow Marsh", isUndiscovered = false }, { name = "Gadgetzan, Tanaris", isUndiscovered = true } } end
        return {}
    end }
    RR.recordTaxi()
    k = RR.knownTaxi() or {}
    ok(k["Theramore Isle, Dustwallow Marsh"], "every continent is read through the continent taxi list")
    ok(not k["Gadgetzan, Tanaris"], "an undiscovered point is not known")
    C_TaxiMap, C_Map = nil, nil
    QUESTMEISTER_DB = nil
end
io.write(string.format("%d passed, %d failed\n", passed, failed))
if failed > 0 then os.exit(1) end
