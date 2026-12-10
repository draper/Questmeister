-- Questmeister Terrain.lua (Dec 9 2026): the terrain gate for Questmeister's own navigation (Guide.lua).
local _, QM = ...
local NAV, ZF = QM.NAV, QM.ZF
local G = NAV.G

-- Elevation is a pass or block check, nothing more. TerrainGate.lua (tools/terrain_gate.py, from the
-- client's terrain files) marks cliff faces: terrain too steep to walk whose steep patch spans more than
-- a small step. A straight walk (onto the roads, off them, or straight to the goal) that crosses a cliff
-- face is not allowed; a gentle slope, a small step or a gap through a ridge is. Walked and recorded
-- corridors stay the backbone: their road edges are never checked. An approximate road edge is closed
-- only when the terrain shows a cliff on it and no structure is known there (TERRAIN_OVER).
-- Where no terrain was read (most of the world), the answer is "unknown" and routes are as before.
-- Heights never change a route's cost; they only allow or block a crossing.
local TILE = 1600 / 3
local CHUNK = TILE / 16
local QUAD = CHUNK / 8
local EDGE = 32 * TILE
G.TERRAIN_STEP = 2         -- yards between checks along a crossing
G.TERRAIN_SLACK = 6        -- the first and last yards of a crossing are not checked (you are already there)
G.TERRAIN_CHECK_YARDS = 25 -- the game's map to world conversion must match TerrainGate's known spots this well

-- Road edges over structures the terrain files do not hold (bridges, stairs, gates): kept even when the
-- terrain under them is a cliff.
G.TERRAIN_OVER = {
    ["sw_gate sw_voh"] = "the bridge over the moat at the city gate",
}

local T = { ready = nil }
G.T = T

local function pow2(c)
    return 2 ^ c
end

-- Builds the tile set once and checks the world conversion against the known spots. Returns the data or nil.
function G.terrain()
    if T.ready ~= nil then
        return T.ready or nil
    end
    local data = QM.TERRAIN_GATE
    T.ready, T.why, T.tiles = false, nil, {}
    if type(data) ~= "table" or type(data.tiles) ~= "table" or type(data.cliff) ~= "table" then
        T.why = "no terrain data"
        return nil
    end
    local n = 0
    for inst, list in pairs(data.tiles) do
        T.tiles[inst] = {}
        for _, s in ipairs(list) do
            T.tiles[inst][s] = true
            n = n + 1
        end
    end
    T.count = n
    for _, c in ipairs(data.check or {}) do
        local wx, wy = ZF.worldPos(c[1], c[2] / 100, c[3] / 100)
        if not (wx and wy) then
            T.why = "the game gave no world position for map " .. tostring(c[1])
            return nil
        end
        local dx, dy = wx - c[4], wy - c[5]
        if math.sqrt(dx * dx + dy * dy) > G.TERRAIN_CHECK_YARDS then
            T.why = string.format("map %d %.1f,%.1f is %.0f,%.0f in the game but %.0f,%.0f in the terrain data",
                c[1], c[2], c[3], wx, wy, c[4], c[5])
            return nil
        end
    end
    T.ready = data
    return data
end

-- true: a cliff face; false: terrain read, no cliff; nil: no terrain read here.
function G.cliffAt(wi, wx, wy)
    local data = G.terrain()
    if not data or not (wi and wx and wy) then
        return nil
    end
    local tiles = T.tiles[wi]
    if not tiles then
        return nil
    end
    local u = math.floor((EDGE - wy) / QUAD)
    local v = math.floor((EDGE - wx) / QUAD)
    local cu, cv = math.floor(u / 8), math.floor(v / 8)
    if not tiles[math.floor(cu / 16) .. " " .. math.floor(cv / 16)] then
        return nil
    end
    local s = data.cliff[wi] and data.cliff[wi][cu * 1024 + cv]
    if not s then
        return false
    end
    local r, c = v % 8, u % 8
    local b = tonumber(s:sub(r * 2 + 1, r * 2 + 2), 16) or 0
    return math.floor(b / pow2(c)) % 2 == 1
end

-- A straight walk from a to b (points with wx, wy, wi): "cliff", "ok" (all on read terrain, no cliff)
-- or "unknown" (some or all of it off the read terrain, no cliff where it was read).
function G.crossing(a, b)
    if not (G.world(a) and G.world(b)) or a.wi ~= b.wi or not G.terrain() or not T.tiles[a.wi] then
        return "unknown"
    end
    -- An end on a cliff face is most likely under or over the terrain (a mine, a cave, a building,
    -- a bridge): the terrain cannot speak for that walk.
    if G.cliffAt(a.wi, a.wx, a.wy) or G.cliffAt(b.wi, b.wx, b.wy) then
        return "unknown"
    end
    local dx, dy = b.wx - a.wx, b.wy - a.wy
    local d = math.sqrt(dx * dx + dy * dy)
    if d <= 2 * G.TERRAIN_SLACK then
        local here = G.cliffAt(a.wi, a.wx + dx / 2, a.wy + dy / 2)
        return here == nil and "unknown" or "ok"
    end
    local n = math.max(1, math.ceil((d - 2 * G.TERRAIN_SLACK) / G.TERRAIN_STEP))
    local known = true
    for i = 0, n do
        local t = (G.TERRAIN_SLACK + (d - 2 * G.TERRAIN_SLACK) * i / n) / d
        local c = G.cliffAt(a.wi, a.wx + dx * t, a.wy + dy * t)
        if c then
            return "cliff"
        elseif c == nil then
            known = false
        end
    end
    return known and "ok" or "unknown"
end

-- True when a straight walk from a to b crosses a cliff face. Unknown terrain is never blocked.
function G.blocked(a, b)
    return G.crossing(a, b) == "cliff"
end

-- Is this road edge trusted as it is? Edges in walked (recorded) zones always are.
function G.edgeTrusted(a, b, roads)
    local zones = roads and roads.zones or {}
    local za = zones[G.zoneOf(a.map) or a.map] or zones[a.map]
    local zb = zones[G.zoneOf(b.map) or b.map] or zones[b.map]
    return za == "recorded" and zb == "recorded"
end

-- For /questmeister nav: one line about the terrain gate.
function G.terrainStatus()
    local data = G.terrain()
    local g = G.graph()
    if not data then
        return "terrain gate off: " .. tostring(T.why or "no terrain data")
    end
    return string.format("terrain gate on: %d terrain tiles (build %s), %d road edges closed by cliffs, %d kept over a structure; elsewhere unknown, routes as before.",
        T.count or 0, tostring(data.terrainBuild), g.cliffClosed or 0, g.cliffKept or 0)
end
