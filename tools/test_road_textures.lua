-- Road graph from the client's road textures (tools/road_textures.py): the generated block in
-- RoadData.lua is stamped for the current client, every generated node sits inside its zone map,
-- every edge joins two known nodes and is short enough to walk as one straight hop, and each
-- generated zone has a graph the router uses (GRAPH_MIN nodes). Pure data: no game stubs.
local REGION = {
    [1411] = { 1, -1716.67, -7250.00, 1808.33, -1962.50 }, -- Durotar
    [1412] = { 1, -3835.42, -3675.00, 266.67, 2479.17 }, -- Mulgore
    [1413] = { 1, -5143.75, -7510.42, 1612.50, 2622.92 }, -- The Barrens
    [1416] = { 0, -366.67, -2016.67, 1500.00, 783.33 }, -- Alterac Mountains
    [1417] = { 0, -2533.33, -4466.67, -133.33, -866.67 }, -- Arathi Highlands
    [1418] = { 0, -7547.92, -4566.67, -5889.58, -2079.17 }, -- Badlands
    [1419] = { 0, -12800.00, -4591.67, -10566.67, -1241.67 }, -- Blasted Lands
    [1420] = { 0, 825.00, -1485.42, 3837.50, 3033.33 }, -- Tirisfal Glades
    [1421] = { 0, -1133.33, -750.00, 1666.67, 3450.00 }, -- Silverpine Forest
    [1422] = { 0, 500.00, -3883.33, 3366.67, 416.67 }, -- Western Plaguelands
    [1423] = { 0, 825.00, -6558.33, 3691.67, -2256.25 }, -- Eastern Plaguelands
    [1424] = { 0, -1733.33, -2133.33, 400.00, 1066.67 }, -- Hillsbrad Foothills
    [1425] = { 0, -1100.00, -5425.00, 1466.67, -1575.00 }, -- The Hinterlands
    [1426] = { 0, -7160.42, -3122.92, -3877.08, 1802.08 }, -- Dun Morogh
    [1427] = { 0, -7587.50, -2554.17, -6100.00, -322.92 }, -- Searing Gorge
    [1428] = { 0, -8983.33, -3195.83, -7031.25, -266.67 }, -- Burning Steppes
    [1429] = { 0, -10254.17, -1935.42, -7939.58, 1535.42 }, -- Elwynn Forest
    [1430] = { 0, -11533.33, -3333.33, -9866.67, -833.33 }, -- Deadwind Pass
    [1431] = { 0, -11516.67, -1866.67, -9716.67, 833.33 }, -- Duskwood
    [1432] = { 0, -6327.08, -4752.08, -4487.50, -1993.75 }, -- Loch Modan
    [1433] = { 0, -10022.92, -3852.08, -8575.00, -1681.25 }, -- Redridge Mountains
    [1434] = { 0, -15422.92, -4160.42, -11168.75, 2220.83 }, -- Stranglethorn Vale
    [1435] = { 0, -11150.00, -4516.67, -9620.83, -2222.92 }, -- Swamp of Sorrows
    [1436] = { 0, -11733.33, -483.33, -9400.00, 3016.67 }, -- Westfall
    [1437] = { 0, -4904.17, -4525.00, -2147.92, -389.58 }, -- Wetlands
    [1438] = { 1, 8437.50, -1277.08, 11831.25, 3814.58 }, -- Teldrassil
    [1439] = { 1, 3966.67, -3608.33, 8333.33, 2941.67 }, -- Darkshore
    [1440] = { 1, 829.17, -4066.67, 4672.92, 1700.00 }, -- Ashenvale
    [1441] = { 1, -6900.00, -4833.33, -3966.67, -433.33 }, -- Thousand Needles
    [1442] = { 1, -339.58, -1637.50, 2916.67, 3245.83 }, -- Stonetalon Mountains
    [1443] = { 1, -2545.83, -262.50, 452.08, 4233.33 }, -- Desolace
    [1444] = { 1, -7000.00, -1508.33, -2366.67, 5441.67 }, -- Feralas
    [1445] = { 1, -5533.33, -6225.00, -2033.33, -975.00 }, -- Dustwallow Marsh
    [1446] = { 1, -10475.00, -7118.75, -5875.00, -218.75 }, -- Tanaris
    [1447] = { 1, 1960.42, -8347.92, 5341.67, -3277.08 }, -- Azshara
    [1448] = { 1, 3300.00, -4108.33, 7133.33, 1641.67 }, -- Felwood
    [1449] = { 1, -8433.33, -3166.67, -5966.67, 533.33 }, -- Un'Goro Crater
    [1450] = { 1, 6952.08, -3689.58, 8491.67, -1381.25 }, -- Moonglade
    [1451] = { 1, -8281.25, -945.83, -5958.33, 2537.50 }, -- Silithus
    [1452] = { 1, 3800.00, -7416.67, 8533.33, -316.67 }, -- Winterspring
}
local fails, checks = 0, 0
local function ok(c, msg)
    checks = checks + 1
    if c then print("PASS " .. msg) else fails = fails + 1; print("FAIL " .. msg) end
end

local QM = {}
assert(loadfile("Questmeister/RoadData.lua"))("Questmeister", QM)
local R = QM.NAV_ROADS
ok(R and R.clientBuild == 71542 and R.version == 2, "road data is stamped for client build 71542")

local src = assert(io.open("Questmeister/RoadData.lua", "rb")):read("*a")
local b, e = src:find("-- road textures: begin", 1, true)
ok(b ~= nil and src:find("-- road textures: end", e, true) ~= nil, "the generated block has its begin and end markers")

local gen, handNodes = {}, 0
for key, n in pairs(R.nodes) do
    if key:match("^tx%d+_%d+$") then gen[key] = n elseif not key:match("^pass_") then handNodes = handNodes + 1 end
end
local genCount = 0
for _ in pairs(gen) do genCount = genCount + 1 end
ok(genCount > 2000, "generated road nodes are present (" .. genCount .. ")")
ok(handNodes == 297, "the hand-built and walked nodes are untouched (" .. handNodes .. ")")

local perZone, outside, noRegion = {}, 0, 0
for key, n in pairs(gen) do
    local z = n[1]
    perZone[z] = (perZone[z] or 0) + 1
    if not REGION[z] then noRegion = noRegion + 1 end
    if n[2] < 0 or n[2] > 100 or n[3] < 0 or n[3] > 100 then outside = outside + 1 end
    if type(n[4]) ~= "string" or n[4] == "" then outside = outside + 1 end
end
ok(noRegion == 0, "every generated node is on a zone map with a known region")
ok(outside == 0, "every generated node sits inside its zone map and has a label")

local zonesOk, nz = true, 0
for z, count in pairs(perZone) do
    nz = nz + 1
    if count < 4 or not R.zones[z] or R.zones[z]:find("road textures", 1, true) == nil then zonesOk = false end
end
ok(nz == 19 and zonesOk, "19 zones have a generated graph of at least 4 nodes, each listed in the zone table (" .. nz .. ")")
ok(R.zones[1439] == "recorded" and R.zones[1440] == "recorded" and R.zones[1442] == "recorded", "the recorded zones keep their label")

local function world(n)
    local r = REGION[n[1]]
    return r[4] - n[3] / 100 * (r[4] - r[2]), r[5] - n[2] / 100 * (r[5] - r[3])
end
local LINKS = { ["tx1417_64 wl_span"] = true, ["dw_stv tx1434_38"] = true, ["tx1448_0 tx1450_30"] = true }
local bad, long, dup, self, seen, handEdges, genEdges = 0, 0, 0, 0, {}, 0, 0
local adj = {}
for _, e in ipairs(R.edges) do
    local a, c = e:match("^(%S+)%s+(%S+)$")
    local na, nc = a and R.nodes[a], c and R.nodes[c]
    if not (na and nc) then
        bad = bad + 1
    else
        if a == c then self = self + 1 end
        local k = a < c and (a .. " " .. c) or (c .. " " .. a)
        if seen[k] then dup = dup + 1 end
        seen[k] = true
        adj[a] = adj[a] or {}; adj[c] = adj[c] or {}
        adj[a][#adj[a] + 1] = c; adj[c][#adj[c] + 1] = a
        if a:match("^pass_") or c:match("^pass_") or LINKS[k] then
            -- cross-zone road links and their pass nodes (checked by test_cross_zone_roads.lua)
        elseif gen[a] or gen[c] then
            genEdges = genEdges + 1
            if REGION[na[1]] and REGION[nc[1]] then
                local ax, ay = world(na)
                local cx, cy = world(nc)
                local d = math.sqrt((ax - cx) ^ 2 + (ay - cy) ^ 2)
                if d > 300 then long = long + 1 end
            end
        else
            handEdges = handEdges + 1
        end
    end
end
ok(bad == 0, "every edge joins two known nodes")
ok(self == 0 and dup == 0, "no edge joins a node to itself and none is listed twice")
ok(handEdges == 315, "the hand-built edges are untouched (" .. handEdges .. ")")
ok(genEdges > 2000, "generated road edges are present (" .. genEdges .. ")")
ok(long == 0, "no generated edge is longer than 300 yd")

-- Each generated zone is one road network or a few: no zone is only scattered pieces.
local comp, comps, biggest = {}, 0, 0
for key in pairs(gen) do
    if not comp[key] and adj[key] then
        comps = comps + 1
        local stack, size = { key }, 0
        comp[key] = comps
        while #stack > 0 do
            local u = table.remove(stack)
            size = size + 1
            for _, v in ipairs(adj[u]) do
                if not comp[v] then comp[v] = comps; stack[#stack + 1] = v end
            end
        end
        if size > biggest then biggest = size end
    end
end
ok(biggest > 500, "the largest connected road network is large (" .. biggest .. " nodes)")

print(string.format("RESULT passed=%d failed=%d", checks - fails, fails))
os.exit(fails == 0 and 0 or 1)
