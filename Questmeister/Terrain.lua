-- Questmeister Terrain.lua. Three-state ground for a straight walk.
-- "clear" is inside a covered tile and off the cliff quads.
-- "blocked" hits a cliff quad.
-- "unknown" is a tile the mask does not cover. Missing ground is never treated as clear.
local _, QM = ...

local Terrain = {}
QM.Terrain = Terrain

local function num(v)
    if type(v) ~= "number" then
        return nil
    end
    return v
end

-- Same world projection as the client's terrain tiles: 32 tiles on a side,
-- 128 quads across one tile, 8 quads across one chunk.
local TILE_YARDS = 533 + 1 / 3
local EDGE = 32 * TILE_YARDS
local QUAD = TILE_YARDS / 128

local function spaceKey(s)
    local a, b = string.match(tostring(s), "^(-?%d+)[, ](-?%d+)$")
    if a then
        return a .. " " .. b
    end
    return nil
end

local function tileSet(list)
    local set = {}
    if type(list) ~= "table" then
        return set
    end
    if type(list[1]) == "string" then
        for _, s in ipairs(list) do
            local k = spaceKey(s) or tostring(s)
            set[k] = true
        end
        return set
    end
    for k, v in pairs(list) do
        if v then
            local key = spaceKey(k) or tostring(k)
            set[key] = true
        end
    end
    return set
end

-- A legacy mask may list cliff chunks and omit the covered-tile set.
-- Build that set once from numeric chunk keys. An explicit tiles table is left as given.
local function ensureTiles(gate)
    if gate._tilesReady and gate._tileSrc == gate.tiles then
        return
    end
    gate._tilesReady = true
    gate._tileSrc = gate.tiles
    gate._tileSet = {}
    if type(gate.tiles) == "table" then
        for wi, list in pairs(gate.tiles) do
            gate._tileSet[wi] = tileSet(list)
        end
        return
    end
    local cliffs = gate.cliff
    if type(cliffs) ~= "table" then
        return
    end
    for wi, chunks in pairs(cliffs) do
        if type(chunks) == "table" then
            local set = {}
            gate._tileSet[wi] = set
            for ck in pairs(chunks) do
                local n = tonumber(ck)
                if n then
                    local cu = math.floor(n / 1024)
                    local cv = n - cu * 1024
                    set[math.floor(cu / 16) .. " " .. math.floor(cv / 16)] = true
                else
                    local a, b = string.match(tostring(ck), "^(-?%d+)[, ](-?%d+)$")
                    if a then
                        set[a .. " " .. b] = true
                    end
                end
            end
        end
    end
end

local function gateOf()
    local v2 = QM.TERRAIN_GATE_V2
    local gate
    if type(v2) == "table" and type(v2.tiles) == "table" and type(v2.cliff) == "table" then
        gate = v2
    else
        gate = QM.TERRAIN_GATE
    end
    if type(gate) ~= "table" then
        return nil
    end
    ensureTiles(gate)
    return gate
end

local function locate(wx, wy)
    local u = math.floor((EDGE - wy) / QUAD)
    local v = math.floor((EDGE - wx) / QUAD)
    local cu, cv = math.floor(u / 8), math.floor(v / 8)
    local tileKey = math.floor(cu / 16) .. " " .. math.floor(cv / 16)
    local chunkKey = cu * 1024 + cv
    local r, c = v % 8, u % 8
    return tileKey, chunkKey, r, c
end

function Terrain.pointState(wi, wx, wy)
    wi = num(wi) or 0
    wx, wy = num(wx), num(wy)
    if not wx or not wy then
        return "unknown"
    end
    local gate = gateOf()
    if not gate then
        return "unknown"
    end
    local tileKey, chunkKey, r, c = locate(wx, wy)
    local tiles = gate._tileSet and gate._tileSet[wi]
    if type(tiles) ~= "table" or not tiles[tileKey] then
        return "unknown"
    end
    local cliffs = type(gate.cliff) == "table" and gate.cliff[wi] or nil
    local s = type(cliffs) == "table" and cliffs[chunkKey] or nil
    if type(s) ~= "string" then
        return "clear"
    end
    local b = tonumber(s:sub(r * 2 + 1, r * 2 + 2), 16) or 0
    if math.floor(b / (2 ^ c)) % 2 == 1 then
        return "blocked"
    end
    return "clear"
end

function Terrain.segmentState(wi, x1, y1, x2, y2)
    x1, y1, x2, y2 = num(x1), num(y1), num(x2), num(y2)
    if not x1 or not y1 or not x2 or not y2 then
        return "unknown"
    end
    local dx, dy = x2 - x1, y2 - y1
    local dist = math.sqrt(dx * dx + dy * dy)
    local steps = 1
    if dist > 4 then
        steps = math.ceil(dist / 4)
    end
    local unknown = false
    for i = 0, steps do
        local t = i / steps
        local st = Terrain.pointState(wi, x1 + dx * t, y1 + dy * t)
        if st == "blocked" then
            return "blocked"
        end
        if st == "unknown" then
            unknown = true
        end
    end
    if unknown then
        return "unknown"
    end
    return "clear"
end
