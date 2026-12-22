-- Phase C gates for the world-yard solver and the three-state terrain mask.
-- Usage: lua5.1 tests/test_phaseC_gates.lua <repo>
-- With the empty shells, gates 2 to 5 use a small stand-in graph.
-- When the build tables are filled in, those gates use the real roads.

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

local function loadqm(path, QM)
    local chunk, err = loadfile(REPO .. "/" .. path)
    if not chunk then
        error(err)
    end
    chunk("Questmeister", QM)
end

local QM = { NAV = {} }
loadqm("Questmeister/Data/RoadsEK.lua", QM)
loadqm("Questmeister/Data/RoadsKal.lua", QM)
loadqm("Questmeister/Data/TerrainMask.lua", QM)
loadqm("Questmeister/Terrain.lua", QM)
loadqm("Questmeister/Solver.lua", QM)
loadqm("Questmeister/Route.lua", QM)

local function zoneNodes(map)
    local data = QM.ROAD_DATA_V2
    local zone = data and data.zones and data.zones[map]
    if zone and type(zone.nodes) == "table" then
        return #zone.nodes
    end
    return 0
end

local function realZone(map)
    return zoneNodes(map) >= 20
end

-- ---------------------------------------------------------------- gate 1
io.write("-- gate 1 schema\n")
ok(type(QM.ROAD_DATA_V2) == "table", "ROAD_DATA_V2 exists")
ok(type(QM.ROAD_DATA_V2.zones) == "table", "ROAD_DATA_V2.zones exists")
ok(QM.ROAD_DATA_V2.build == "1.60.1.71542" or type(QM.ROAD_DATA_V2.build) == "string", "road build string is set")
ok(type(QM.TERRAIN_GATE_V2) == "table", "TERRAIN_GATE_V2 exists")
ok(type(QM.TERRAIN_GATE_V2.tileYards) == "number", "tile size is set")
ok(type(QM.TERRAIN_GATE_V2.chunkYards) == "number", "chunk size is set")
ok(type(QM.TERRAIN_GATE_V2.quadYards) == "number", "quad size is set")
ok(type(QM.TERRAIN_GATE_V2.tiles) == "table" and type(QM.TERRAIN_GATE_V2.cliff) == "table", "tiles and cliff tables exist")
ok(type(QM.Terrain.pointState) == "function", "Terrain.pointState")
ok(type(QM.Terrain.segmentState) == "function", "Terrain.segmentState")
ok(QM.Terrain.pointState(0, 60000, 60000) == "unknown", "an uncovered point is unknown, not clear")
ok(type(QM.Solver.solve) == "function" and type(QM.Solver.reset) == "function", "Solver.solve and reset")
ok(type(QM.Route.Build) == "function" and type(QM.Route.Drawable) == "function", "Route.Build")
local savedRoads = QM.ROAD_DATA_V2
local savedMask = QM.TERRAIN_GATE_V2

local function restore()
    QM.ROAD_DATA_V2 = savedRoads
    QM.TERRAIN_GATE_V2 = savedMask
    if type(savedMask) == "table" then
        savedMask._tilesReady = nil
    end
    QM.Solver.reset()
end

local function useFixtures()
    QM.ROAD_DATA_V2 = {
        build = (savedRoads and savedRoads.build) or "1.60.1.71542",
        zones = {},
    }
    QM.TERRAIN_GATE_V2 = {
        build = "1.60.1.71542",
        tileYards = 533.333333,
        chunkYards = 33.333333,
        quadYards = 4.166667,
        tiles = { [0] = {}, [1] = {} },
        cliff = { [0] = {}, [1] = {} },
    }
    QM.Solver.reset()
end

-- Same ADT projection Terrain.lua uses: 32 tiles, 128 quads per tile, 8 per chunk.
local TILE_YARDS = 533 + 1 / 3
local EDGE = 32 * TILE_YARDS
local QUAD = TILE_YARDS / 128

local function adtAt(wx, wy)
    local u = math.floor((EDGE - wy) / QUAD)
    local v = math.floor((EDGE - wx) / QUAD)
    local cu, cv = math.floor(u / 8), math.floor(v / 8)
    local tileKey = math.floor(cu / 16) .. " " .. math.floor(cv / 16)
    local chunkKey = cu * 1024 + cv
    local r, c = v % 8, u % 8
    return tileKey, chunkKey, r, c
end

local function cover(wi, wx, wy)
    local tileKey = adtAt(wx, wy)
    QM.TERRAIN_GATE_V2.tiles[wi] = QM.TERRAIN_GATE_V2.tiles[wi] or {}
    QM.TERRAIN_GATE_V2.tiles[wi][tileKey] = true
    QM.TERRAIN_GATE_V2._tilesReady = nil
end

local function blockQuad(wi, wx, wy)
    local _, chunkKey, r, c = adtAt(wx, wy)
    local chars = {}
    for i = 1, 16 do
        chars[i] = "0"
    end
    QM.TERRAIN_GATE_V2.cliff[wi] = QM.TERRAIN_GATE_V2.cliff[wi] or {}
    local prev = QM.TERRAIN_GATE_V2.cliff[wi][chunkKey]
    if type(prev) == "string" and #prev >= 16 then
        for i = 1, 16 do
            chars[i] = string.sub(prev, i, i)
        end
    end
    local di = r * 2 + 1
    local old = tonumber((chars[di] or "0") .. (chars[di + 1] or "0"), 16) or 0
    local bit = 2 ^ c
    if math.floor(old / bit) % 2 == 0 then
        old = old + bit
    end
    local hex = string.format("%02X", old)
    chars[di] = string.sub(hex, 1, 1)
    chars[di + 1] = string.sub(hex, 2, 2)
    QM.TERRAIN_GATE_V2.cliff[wi][chunkKey] = table.concat(chars)
    cover(wi, wx, wy)
end

local function blockSpan(wi, ax, ay, bx, by, keep)
    local dx, dy = bx - ax, by - ay
    local dist = math.sqrt(dx * dx + dy * dy)
    local steps = 1
    if dist > 4 then
        steps = math.ceil(dist / 4)
    end
    for i = 1, steps - 1 do
        local t = i / steps
        local x = ax + dx * t
        local y = ay + dy * t
        if not keep or keep(x, y) then
            blockQuad(wi, x, y)
        end
    end
end

local function node(mx, my, scale)
    return { wx = mx * scale, wy = my * scale, mx = mx, my = my }
end

local function maxY(pts)
    local m = -1
    for i = 1, #pts do
        local a = pts[i]
        if a.y and a.y > m then
            m = a.y
        end
        local b = pts[i + 1]
        if a.x and a.y and b and b.x and b.y then
            for s = 1, 19 do
                local t = s / 20
                local y = a.y + (b.y - a.y) * t
                if y > m then
                    m = y
                end
            end
        end
    end
    return m
end

local function bandMinY(pts, x0, x1)
    local m = nil
    local function take(x, y)
        if x and y and x >= x0 and x <= x1 then
            if not m or y < m then
                m = y
            end
        end
    end
    for i = 1, #pts do
        take(pts[i].x, pts[i].y)
        local a, b = pts[i], pts[i + 1]
        if a and b and a.x and b.x then
            for s = 1, 19 do
                local t = s / 20
                take(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t)
            end
        end
    end
    return m
end

-- ---------------------------------------------------------------- gate 2
io.write("-- gate 2 Eastvale\n")
useFixtures()
local sampleTile = adtAt(5000, 5000)
QM.TERRAIN_GATE_V2.tiles[0] = { sampleTile }
QM.TERRAIN_GATE_V2.cliff[0] = {}
QM.TERRAIN_GATE_V2._tilesReady = nil
ok(QM.Terrain.pointState(0, 5000, 5000) == "clear", "an array of tx ty strings covers that tile")
local commaTile = string.gsub(sampleTile, " ", ",")
QM.TERRAIN_GATE_V2.tiles[0] = { [commaTile] = true }
QM.TERRAIN_GATE_V2._tilesReady = nil
ok(QM.Terrain.pointState(0, 5000, 5000) == "clear", "a tx,ty map names the same tile")
blockQuad(0, 5000, 5000)
ok(QM.Terrain.pointState(0, 5000, 5000) == "blocked", "the quad bit is the chunk byte at cu*1024+cv")
useFixtures()
if not realZone(1429) then
    local S = 1000
    QM.ROAD_DATA_V2.zones[1429] = {
        inst = 0,
        nodes = {
            node(0.90, 0.70, S),
            node(0.84, 0.70, S),
            node(0.80, 0.70, S),
            node(0.835, 0.66, S),
            node(0.84, 0.80, S),
        },
        edges = {
            { a = 1, b = 2, yds = 60, surf = 1 },
            { a = 2, b = 3, yds = 40, surf = 1 },
            { a = 2, b = 4, yds = 40.3, surf = 2 },
            { a = 2, b = 5, yds = 100, surf = 2 },
        },
    }
    -- The straight shortcut dips across a cliff the east-west road does not use.
    blockSpan(0, 880, 738, 835, 660, function(_, y)
        return math.abs(y - 700) > 12
    end)
end
QM.Solver.reset()
local east = QM.Solver.solve(
    { map = 1429, x = 0.88, y = 0.738, wx = 880, wy = 738, wi = 0 },
    { map = 1429, x = 0.835, y = 0.66, wx = 835, wy = 660, wi = 0, title = "camp" }
)
ok(type(east) == "table" and type(east.pts) == "table" and #east.pts >= 1, "Eastvale returns a path")
if east and east.pts then
    local yTop = maxY(east.pts)
    ok(yTop <= 0.75001, "Eastvale stays at or north of 75% (" .. tostring(yTop) .. ")")
    if not realZone(1429) then
        local onRoad = false
        for i = 1, #east.pts do
            if east.pts[i].y and east.pts[i].y >= 0.695 and east.pts[i].y <= 0.705 then
                onRoad = true
            end
        end
        ok(onRoad, "Eastvale uses the east-west road")
    end
end

-- ---------------------------------------------------------------- gate 3
io.write("-- gate 3 Redridge\n")
if not realZone(1433) then
    local S = 1000
    QM.ROAD_DATA_V2.zones[1433] = {
        inst = 0,
        nodes = {
            node(0.255, 0.655, S),
            node(0.23, 0.70, S),
            node(0.19, 0.72, S),
            node(0.16, 0.70, S),
            node(0.155, 0.705, S),
            node(0.20, 0.60, S),
        },
        edges = {
            { a = 1, b = 2, yds = 52, surf = 1 },
            { a = 2, b = 3, yds = 45, surf = 1 },
            { a = 3, b = 4, yds = 37, surf = 1 },
            { a = 4, b = 5, yds = 8, surf = 1 },
            { a = 1, b = 6, yds = 78, surf = 2 },
            { a = 6, b = 5, yds = 115, surf = 2 },
        },
    }
end
QM.Solver.reset()
local ridge = QM.Solver.solve(
    { map = 1433, x = 0.255, y = 0.655, wx = 255, wy = 655, wi = 0 },
    { map = 1433, x = 0.155, y = 0.705, wx = 155, wy = 705, wi = 0, title = "Lakeshire" }
)
ok(type(ridge) == "table" and type(ridge.pts) == "table", "Redridge returns a path")
if ridge and ridge.pts then
    local low = bandMinY(ridge.pts, 0.16, 0.23)
    ok(low and low >= 0.675, "Redridge bend stays south of 67.5% in the middle (" .. tostring(low) .. ")")
end

-- ---------------------------------------------------------------- gate 4
io.write("-- gate 4 snap\n")
QM.ROAD_DATA_V2.zones[9001] = {
    inst = 0,
    nodes = {
        { wx = 0, wy = 0, mx = 0, my = 0 },
        { wx = 100, wy = 0, mx = 1, my = 0 },
    },
    edges = { { a = 1, b = 2, yds = 100, surf = 1 } },
}
for x = 0, 120, 20 do
    cover(0, x, 0)
    cover(0, x, 20)
end
-- A cliff beside the straight shortcut, off the road itself.
blockSpan(0, 50, 20, 90, 0, function(_, y)
    return y >= 8
end)
QM.Solver.reset()
local snap = QM.Solver.solve(
    { map = 9001, x = 0.5, y = 0.2, wx = 50, wy = 20, wi = 0 },
    { map = 9001, x = 0.9, y = 0, wx = 90, wy = 0, wi = 0, title = "ahead" }
)
ok(type(snap) == "table" and snap.how == "roads", "mid-edge snap follows the road (" .. tostring(snap and snap.how) .. ")")
if snap and snap.pts then
    local rear = false
    local projected = false
    for i = 1, #snap.pts do
        local p = snap.pts[i]
        if p.wx and p.wx < 40 then
            rear = true
        end
        if p.wx and math.abs(p.wx - 50) < 3 and p.wy and math.abs(p.wy) < 3 then
            projected = true
        end
    end
    ok(projected, "the path meets the edge at the projection")
    ok(not rear, "the path does not step back to the rear vertex")
end

-- ---------------------------------------------------------------- gate 5
io.write("-- gate 5 terrain\n")
local clearA = { map = 9002, x = 0, y = 0, wx = 20000, wy = 20000, wi = 0 }
local clearB = { map = 9002, x = 1, y = 0, wx = 20100, wy = 20000, wi = 0, title = "open" }
for x = 19980, 20120, 40 do
    cover(0, x, 20000)
end
ok(QM.Terrain.segmentState(0, clearA.wx, clearA.wy, clearB.wx, clearB.wy) == "clear", "open ground is clear")
QM.Solver.reset()
local clearLeg = QM.Solver.solve(clearA, clearB)
ok(clearLeg and clearLeg.how == "direct" and clearLeg.terrain == "clear", "clear ground may walk straight")

local blkA = { map = 9002, x = 0, y = 0, wx = 30000, wy = 30000, wi = 0 }
local blkB = { map = 9002, x = 1, y = 0, wx = 30100, wy = 30000, wi = 0, title = "far" }
for x = 29980, 30220, 40 do
    for y = 29980, 30120, 40 do
        cover(0, x, y)
    end
end
blockSpan(0, blkA.wx, blkA.wy, blkB.wx, blkB.wy, function(x)
    return x > blkA.wx + 20 and x < blkB.wx - 20
end)
ok(QM.Terrain.segmentState(0, blkA.wx, blkA.wy, blkB.wx, blkB.wy) == "blocked", "the cliff segment is blocked")
QM.ROAD_DATA_V2.zones[9002] = {
    inst = 0,
    nodes = {
        { wx = 30000, wy = 30000, mx = 0, my = 0 },
        { wx = 30000, wy = 30080, mx = 0, my = 1 },
        { wx = 30100, wy = 30080, mx = 1, my = 1 },
        { wx = 30100, wy = 30000, mx = 1, my = 0 },
    },
    edges = {
        { a = 1, b = 2, yds = 80, surf = 1 },
        { a = 2, b = 3, yds = 100, surf = 1 },
        { a = 3, b = 4, yds = 80, surf = 1 },
    },
}
QM.Solver.reset()
local blockedLeg = QM.Solver.solve(blkA, blkB)
ok(blockedLeg and blockedLeg.how == "roads" and blockedLeg.terrain == "blocked", "blocked ground takes the road")
if blockedLeg and blockedLeg.pts then
    local north = false
    for i = 1, #blockedLeg.pts do
        if blockedLeg.pts[i].wy and blockedLeg.pts[i].wy > 30020 then
            north = true
        end
    end
    ok(north, "the blocked shortcut is not the path")
end

local unkA = { map = 9003, x = 0, y = 0, wx = 40000, wy = 40000, wi = 0 }
local unkB = { map = 9003, x = 1, y = 0, wx = 40100, wy = 40000, wi = 0, title = "blank" }
ok(QM.Terrain.segmentState(0, unkA.wx, unkA.wy, unkB.wx, unkB.wy) == "unknown", "missing tiles stay unknown")
QM.ROAD_DATA_V2.zones[9003] = {
    inst = 0,
    nodes = {
        { wx = 40000, wy = 40000, mx = 0, my = 0 },
        { wx = 40050, wy = 40010, mx = 0.5, my = 0.1 },
        { wx = 40100, wy = 40000, mx = 1, my = 0 },
    },
    edges = {
        { a = 1, b = 2, yds = 51, surf = 1 },
        { a = 2, b = 3, yds = 51, surf = 1 },
    },
}
QM.Solver.reset()
local unkLeg = QM.Solver.solve(unkA, unkB)
ok(unkLeg and unkLeg.terrain == "unknown" and unkLeg.how == "roads", "unknown ground prefers the road over a blind shortcut")

-- Compact positional rows, plus an explicit border link the 65 yd stitch cannot see.
local rowA = { map = 9101, x = 0, y = 0, wx = 60000, wy = 60000, wi = 0 }
local rowB = { map = 9102, x = 1, y = 0, wx = 60480, wy = 60000, wi = 0, title = "over" }
QM.ROAD_DATA_V2.zones[9101] = {
    inst = 0,
    nodes = { { 60000, 60000, 0, 0 }, { 60080, 60000, 0.08, 0 } },
    edges = { { 1, 2, 80, 1 } },
}
QM.ROAD_DATA_V2.zones[9102] = {
    inst = 0,
    nodes = { { 60400, 60000, 0.4, 0 }, { 60480, 60000, 0.48, 0 } },
    edges = { { 1, 2, 80, 1 } },
}
QM.ROAD_DATA_V2.links = nil
QM.Solver.reset()
local unstitched = QM.Solver.solve(rowA, rowB)
ok(unstitched and unstitched.how == "direct", "positional rows farther than 65 yd are not auto-stitched")
QM.ROAD_DATA_V2.links = { { 9101, 2, 9102, 1, 320 } }
QM.Solver.reset()
local linked = QM.Solver.solve(rowA, rowB)
ok(linked and linked.how == "roads", "a positional link stitches the two zones")
local crossed = false
if linked and linked.pts then
    for i = 1, #linked.pts do
        local p = linked.pts[i]
        if p.wx and p.wx >= 60080 and p.wx <= 60400 then
            crossed = true
        end
    end
end
ok(crossed, "the path crosses the border link")
QM.ROAD_DATA_V2.links = { { z1 = 9101, n1 = 2, z2 = 9102, n2 = 1, yds = 320 } }
QM.Solver.reset()
local namedLink = QM.Solver.solve(rowA, rowB)
ok(namedLink and namedLink.how == "roads", "a named link stitches the same border")

-- Eastvale: 238.7 yd of clear timber beside a 694.1 yd road (2.91x, under 3.2x).
local hop = 238.7
local lift = (694.1 - hop) / 2
local ox, oy = 70000, 70000
QM.ROAD_DATA_V2.zones[9200] = {
    inst = 0,
    nodes = {
        { wx = ox, wy = oy, mx = 0, my = 0 },
        { wx = ox, wy = oy + lift, mx = 0, my = 1 },
        { wx = ox + hop, wy = oy + lift, mx = 1, my = 1 },
        { wx = ox + hop, wy = oy, mx = 1, my = 0 },
    },
    edges = {
        { a = 1, b = 2, yds = lift, surf = 1 },
        { a = 2, b = 3, yds = hop, surf = 1 },
        { a = 3, b = 4, yds = lift, surf = 1 },
    },
}
for x = 0, hop, 4 do
    cover(0, ox + x, oy)
    cover(0, ox + x, oy + lift)
end
for y = 0, lift, 4 do
    cover(0, ox, oy + y)
    cover(0, ox + hop, oy + y)
end
ok(QM.Terrain.segmentState(0, ox, oy, ox + hop, oy) == "clear", "the 238.7 yd shortcut is clear ground")
QM.Solver.reset()
local fork = QM.Solver.solve(
    { map = 9200, x = 0, y = 0, wx = ox, wy = oy, wi = 0 },
    { map = 9200, x = 1, y = 0, wx = ox + hop, wy = oy, wi = 0, title = "mill" }
)
ok(fork and fork.how == "roads", "238.7 yd clear stays on the 694 yd road (" .. tostring(fork and fork.how) .. ")")
ok(fork and fork.yards and fork.yards > 680 and fork.yards < 710, "that road measures about 694 yd (" .. tostring(fork and fork.yards) .. ")")

-- An objective 350 yd off a road, on a 1,000 yd straight trip, still leaves by the road.
local jx, jy = 90000, 90000
local along = math.sqrt(1000 * 1000 - 350 * 350)
QM.ROAD_DATA_V2.zones[9300] = {
    inst = 0,
    nodes = {
        { wx = jx, wy = jy, mx = 0, my = 0 },
        { wx = jx + 1000, wy = jy, mx = 1, my = 0 },
    },
    edges = { { a = 1, b = 2, yds = 1000, surf = 1 } },
}
QM.Solver.reset()
local dig = QM.Solver.solve(
    { map = 9300, x = 0, y = 0, wx = jx, wy = jy, wi = 0 },
    { map = 9300, x = 1, y = 1, wx = jx + along, wy = jy + 350, wi = 0, title = "dig" }
)
ok(dig and dig.how == "roads", "a 350 yd off-road goal still joins the road (" .. tostring(dig and dig.how) .. ")")
local exitLeg = nil
if dig and dig.pts and #dig.pts >= 1 then
    local prev = { wx = jx, wy = jy }
    if #dig.pts >= 2 then
        prev = dig.pts[#dig.pts - 1]
    end
    local last = dig.pts[#dig.pts]
    local dx, dy = last.wx - prev.wx, last.wy - prev.wy
    exitLeg = math.sqrt(dx * dx + dy * dy)
end
ok(exitLeg and math.abs(exitLeg - 350) < 1, "the exit leg is 350 yd (" .. tostring(exitLeg) .. ")")
ok(dig and dig.yards and dig.yards > 1200, "the trip follows the road instead of the 1,000 yd straight line (" .. tostring(dig and dig.yards) .. ")")

-- A stub that parks the map at map id * 100000 yards is not the road frame.
QM.ROAD_DATA_V2.zones[9400] = {
    inst = 0,
    nodes = {
        { wx = 0, wy = 0, mx = 0, my = 0 },
        { wx = 1000, wy = 0, mx = 1, my = 0 },
    },
    edges = { { a = 1, b = 2, yds = 1000, surf = 1 } },
}
QM.Solver.reset()
local mismatch = QM.Solver.solve(
    { map = 9400, x = 0.2, y = 0.2, wx = 143700000, wy = 200, wi = 0 },
    { map = 9400, x = 0.8, y = 0.2, wx = 143700000, wy = 400, wi = 0, title = "stub" }
)
ok(mismatch == nil, "a mismatched world frame returns nil instead of a straight walk")

-- Route uses the solver when the v2 table has this zone, and the guide path when it does not.
local built = QM.Route.Build(
    { map = 9002, x = 0, y = 0, wx = 30000, wy = 29000, wi = 0 },
    { { map = 9002, x = 1, y = 0, wx = 30100, wy = 29000, wi = 0, title = "open" } },
    { path = { { map = 9002, x = 9, y = 9 } }, how = "roads" }
)
ok(built.legs[1].why == "direct", "Route.Build asks the solver before the guide path")
QM.ROAD_DATA_V2 = { build = "1.60.1.71542", zones = {} }
QM.Solver.reset()
local plain = QM.Route.Build(
    { map = 1429, x = 0.1, y = 0.1 },
    { { map = 1429, x = 0.2, y = 0.2, title = "spot" } },
    { path = { { map = 1429, x = 0.2, y = 0.2, title = "kept" } }, how = "roads" }
)
ok(plain.legs[1].pts[1].title == "kept", "without v2 roads, Route.Build keeps the guide path")

-- ---------------------------------------------------------------- gate 6
io.write("-- gate 6 checks\n")
QM.Solver.reset()
useFixtures()
if not realZone(1429) and not (QM.ROAD_DATA_V2.zones[1429] and #QM.ROAD_DATA_V2.zones[1429].nodes > 0) then
    local S = 1000
    QM.ROAD_DATA_V2.zones[1429] = {
        inst = 0,
        nodes = { node(0.2, 0.2, S), node(0.4, 0.2, S) },
        edges = { { a = 1, b = 2, yds = 200, surf = 1 } },
    }
end
local function sig(res)
    local s = tostring(res and res.how) .. ":"
    if res and res.pts then
        for i = 1, #res.pts do
            local p = res.pts[i]
            s = s .. string.format("%.2f,%.2f;", p.wx or -1, p.wy or -1)
        end
    end
    return s
end
local againA = QM.Solver.solve(
    { map = 1429, wx = 200, wy = 200, x = 0.2, y = 0.2, wi = 0 },
    { map = 1429, wx = 400, wy = 200, x = 0.4, y = 0.2, wi = 0 }
)
local againB = QM.Solver.solve(
    { map = 1429, wx = 200, wy = 200, x = 0.2, y = 0.2, wi = 0 },
    { map = 1429, wx = 400, wy = 200, x = 0.4, y = 0.2, wi = 0 }
)
ok(sig(againA) == sig(againB) and sig(againA) ~= "nil:", "the same request returns the same path")

local function readAll(path)
    local f = io.open(REPO .. "/" .. path, "rb")
    if not f then
        return ""
    end
    local s = f:read("*a")
    f:close()
    return s
end

local dirty = false
local files = {
    "Questmeister/Terrain.lua", "Questmeister/Solver.lua", "Questmeister/Route.lua",
    "Questmeister/Data/RoadsEK.lua", "Questmeister/Data/RoadsKal.lua", "Questmeister/Data/TerrainMask.lua",
}
for _, path in ipairs(files) do
    local src = readAll(path)
    if src:find("OnUpdate", 1, true) or src:find("card", 1, true) then
        dirty = true
    end
    local lower = src:lower()
    if lower:find("questie", 1, true) or lower:find("tomtom", 1, true) then
        dirty = true
    end
end
ok(not dirty, "new files keep the public wording rules")

local function shellOK(cmd)
    local a, b, c = os.execute(cmd)
    if a == true then
        return b == nil or b == "exit" and (c == nil or c == 0)
    end
    if a == 0 then
        return true
    end
    if type(a) == "number" and a == 0 then
        return true
    end
    return false
end

ok(shellOK("python3 tools/precheck.py"), "precheck.py passes")
ok(shellOK("lua5.1 tools/test_route.lua " .. REPO), "test_route.lua passes")
ok(shellOK("lua5.1 tools/test_layer_parity.lua " .. REPO), "test_layer_parity.lua passes")
ok(shellOK("lua5.1 tools/test_no_outside_refs.lua " .. REPO), "test_no_outside_refs.lua passes")
ok(shellOK("lua5.1 tools/run_tests.lua " .. REPO), "run_tests.lua passes")

restore()

-- ---------------------------------------------------------------- gate 7
-- Compiled roads stay untouched through the synthetic gates. When both zones
-- are filled in, check the same walks against those nodes.
io.write("-- gate 7 real data\n")

local function nodeXY(n)
    if type(n) ~= "table" then
        return nil
    end
    if type(n.wx) == "number" or type(n.mx) == "number" then
        return n.wx, n.wy, n.mx, n.my
    end
    return n[1], n[2], n[3], n[4]
end

local function solve3(rows, v)
    local a = {
        { rows[1][1], rows[1][2], rows[1][3], v[1] },
        { rows[2][1], rows[2][2], rows[2][3], v[2] },
        { rows[3][1], rows[3][2], rows[3][3], v[3] },
    }
    for col = 1, 3 do
        local piv, best = col, math.abs(a[col][col])
        for row = col + 1, 3 do
            local mag = math.abs(a[row][col])
            if mag > best then
                best, piv = mag, row
            end
        end
        if best < 1e-12 then
            return nil
        end
        if piv ~= col then
            a[col], a[piv] = a[piv], a[col]
        end
        local div = a[col][col]
        for c = col, 4 do
            a[col][c] = a[col][c] / div
        end
        for row = 1, 3 do
            if row ~= col then
                local f = a[row][col]
                for c = col, 4 do
                    a[row][c] = a[row][c] - f * a[col][c]
                end
            end
        end
    end
    return a[1][4], a[2][4], a[3][4]
end

-- wx = a0 + a1*mx + a2*my, wy = b0 + b1*mx + b2*my.
-- Map east feeds world Y and map south feeds world X on the live client.
-- The same fit also covers fixtures where each axis stands alone.
local function fitZone(nodes)
    local s00, s01, s02 = 0, 0, 0
    local s11, s12, s22 = 0, 0, 0
    local x0, x1, x2 = 0, 0, 0
    local y0, y1, y2 = 0, 0, 0
    local n, maxAbs = 0, 0
    for i = 1, #nodes do
        local wx, wy, mx, my = nodeXY(nodes[i])
        if type(wx) == "number" and type(wy) == "number" and type(mx) == "number" and type(my) == "number" then
            n = n + 1
            s00 = s00 + 1
            s01 = s01 + mx
            s02 = s02 + my
            s11 = s11 + mx * mx
            s12 = s12 + mx * my
            s22 = s22 + my * my
            x0 = x0 + wx
            x1 = x1 + mx * wx
            x2 = x2 + my * wx
            y0 = y0 + wy
            y1 = y1 + mx * wy
            y2 = y2 + my * wy
            local am = math.abs(mx)
            if math.abs(my) > am then
                am = math.abs(my)
            end
            if am > maxAbs then
                maxAbs = am
            end
        end
    end
    if n < 3 then
        return nil
    end
    local ata = {
        { s00, s01, s02 },
        { s01, s11, s12 },
        { s02, s12, s22 },
    }
    local a0, a1, a2 = solve3(ata, { x0, x1, x2 })
    local b0, b1, b2 = solve3(ata, { y0, y1, y2 })
    if not (a0 and b0) then
        return nil
    end
    local det = a1 * b2 - a2 * b1
    if math.abs(det) < 1e-8 then
        return nil
    end
    local frac = maxAbs <= 1.5
    local function forward(mx, my)
        return a0 + a1 * mx + a2 * my, b0 + b1 * mx + b2 * my
    end
    local function back(wx, wy)
        local dx, dy = wx - a0, wy - b0
        local mx = (dx * b2 - dy * a2) / det
        local my = (a1 * dy - b1 * dx) / det
        if frac then
            return mx * 100, my * 100
        end
        return mx, my
    end
    return forward, back, frac
end

local inverse = {}

local function worldAt(map, px, py)
    local roads = QM.ROAD_DATA_V2
    local zone = roads and roads.zones and roads.zones[map]
    local fit, back, frac
    if zone and type(zone.nodes) == "table" then
        fit, back, frac = fitZone(zone.nodes)
        inverse[map] = back
    end
    local zf = QM.ZF
    if zf and type(zf.worldPos) == "function" then
        local wx, wy, wi = zf.worldPos(map, px / 100, py / 100)
        if type(wx) == "number" and type(wy) == "number" then
            return wx, wy, wi or (zone and zone.inst) or 0
        end
    end
    if not fit then
        return nil
    end
    local mx, my = px, py
    if frac then
        mx, my = px / 100, py / 100
    end
    local wx, wy = fit(mx, my)
    return wx, wy, zone.inst or 0
end

local function maxPct(map, pts)
    local back = inverse[map]
    local m = -1
    local function take(wx, wy)
        if not (back and wx and wy) then
            return
        end
        local _, py = back(wx, wy)
        if py and py > m then
            m = py
        end
    end
    for i = 1, #pts do
        take(pts[i].wx, pts[i].wy)
        local a, b = pts[i], pts[i + 1]
        if a and b and a.wx and b.wx and a.wy and b.wy then
            for s = 1, 19 do
                local t = s / 20
                take(a.wx + (b.wx - a.wx) * t, a.wy + (b.wy - a.wy) * t)
            end
        end
    end
    return m
end

local function bandMinPct(map, pts, x0, x1)
    local back = inverse[map]
    local m = nil
    local function take(wx, wy)
        if not (back and wx and wy) then
            return
        end
        local px, py = back(wx, wy)
        if px and py and px >= x0 and px <= x1 then
            if not m or py < m then
                m = py
            end
        end
    end
    for i = 1, #pts do
        take(pts[i].wx, pts[i].wy)
        local a, b = pts[i], pts[i + 1]
        if a and b and a.wx and b.wx and a.wy and b.wy then
            for s = 1, 19 do
                local t = s / 20
                take(a.wx + (b.wx - a.wx) * t, a.wy + (b.wy - a.wy) * t)
            end
        end
    end
    return m
end

local function solvePct(map, ax, ay, bx, by, title)
    local awx, awy, awi = worldAt(map, ax, ay)
    local bwx, bwy, bwi = worldAt(map, bx, by)
    if not (awx and bwx) then
        return nil
    end
    QM.Solver.reset()
    return QM.Solver.solve(
        { map = map, x = ax, y = ay, wx = awx, wy = awy, wi = awi or bwi or 0 },
        { map = map, x = bx, y = by, wx = bwx, wy = bwy, wi = bwi or awi or 0, title = title }
    )
end

local function richZone(map)
    local roads = QM.ROAD_DATA_V2
    local zone = roads and roads.zones and roads.zones[map]
    return zone and type(zone.nodes) == "table" and #zone.nodes >= 50
end

ok(QM.Terrain.pointState(0, 60000, 60000) == "unknown", "60000,60000 stays unknown on the loaded mask")

local function near(a, b)
    return type(a) == "number" and math.abs(a - b) < 0.05
end
local aligned = {
    { wx = 0, wy = 0, mx = 0, my = 0 },
    { wx = 1000, wy = 0, mx = 1, my = 0 },
    { wx = 0, wy = 2000, mx = 0, my = 1 },
}
local fitA = fitZone(aligned)
local ax, ay
if fitA then
    ax, ay = fitA(0.25, 0.4)
end
ok(fitA and near(ax, 250) and near(ay, 800), "an axis-aligned node pair maps back to world yards")
local swapped = {
    { wx = 1000 - 80 * 0.3, wy = 2000 - 90 * 0.2, mx = 0.2, my = 0.3 },
    { wx = 1000 - 80 * 0.3, wy = 2000 - 90 * 0.8, mx = 0.8, my = 0.3 },
    { wx = 1000 - 80 * 0.7, wy = 2000 - 90 * 0.2, mx = 0.2, my = 0.7 },
}
local fitW, backW = fitZone(swapped)
local wx, wy, px, py
if fitW then
    wx, wy = fitW(0.5, 0.4)
end
if backW then
    px, py = backW(1000 - 80 * 0.4, 2000 - 90 * 0.5)
end
ok(fitW and near(wx, 1000 - 32) and near(wy, 2000 - 45), "map east feeds world Y and map south feeds world X")
ok(backW and near(px, 50) and near(py, 40), "the same fit reads a world point back as map percent")

if richZone(1429) and richZone(1433) then
    local east = solvePct(1429, 88.0, 73.8, 83.5, 66.0, "Eastvale")
    ok(east and east.how == "roads", "Elwynn Eastvale stays on the road (" .. tostring(east and east.how) .. ")")
    if east and east.pts then
        local yTop = maxPct(1429, east.pts)
        ok(yTop <= 75.01, "Elwynn Eastvale stays at or north of 75% (" .. tostring(yTop) .. ")")
    end
    local ridge = solvePct(1433, 25.5, 65.5, 15.5, 70.5, "Lakeshire")
    ok(ridge and ridge.how == "roads", "Redridge stays on the road (" .. tostring(ridge and ridge.how) .. ")")
    if ridge and ridge.pts then
        local low = bandMinPct(1433, ridge.pts, 16, 23)
        ok(low and low >= 67.5, "Redridge bend stays south of 67.5% in the middle (" .. tostring(low) .. ")")
    end
else
    io.write("compiled Eastvale and Redridge zones are not loaded; those checks wait for them\n")
end

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then
    os.exit(1)
end
