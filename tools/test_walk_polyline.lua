-- Walking polyline cache, map conversion, multi-stop chaining, overlay redraw,
-- combat and unreachable fallback, and unchanged blue route-dot styling.
-- Usage: lua5.1 tools/test_walk_polyline.lua <repo>

local REPO = arg[1] or "."
local ROOT = REPO .. "/Questmeister"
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

local function readAll(path)
    local f = io.open(path, "rb")
    if not f then
        return nil
    end
    local s = f:read("*a")
    f:close()
    return s
end

local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local b64 = {}
for i = 1, #alphabet do
    b64[alphabet:sub(i, i)] = i - 1
end
local function decodeBase64(data)
    data = data:gsub("%s", ""):gsub("=", "")
    local out, n, buf, bits = {}, 0, 0, 0
    for i = 1, #data do
        local v = b64[data:sub(i, i)]
        if not v then
            return nil
        end
        buf = buf * 64 + v
        bits = bits + 6
        if bits >= 8 then
            bits = bits - 8
            n = n + 1
            local shift = 2 ^ bits
            out[n] = string.char(math.floor(buf / shift) % 256)
            buf = buf % shift
        end
    end
    return table.concat(out)
end

local function decompressZlib(raw)
    local inf = os.tmpname()
    local outf = os.tmpname()
    local f = assert(io.open(inf, "wb"))
    f:write(raw)
    f:close()
    local cmd = string.format(
        "python3 -c \"import zlib,sys; open(sys.argv[2],'wb').write(zlib.decompress(open(sys.argv[1],'rb').read()))\" %q %q",
        inf, outf)
    local rc = os.execute(cmd)
    os.remove(inf)
    if rc ~= 0 and rc ~= true then
        os.remove(outf)
        return nil
    end
    local o = io.open(outf, "rb")
    if not o then
        return nil
    end
    local data = o:read("*a")
    o:close()
    os.remove(outf)
    return data
end

C_EncodingUtil = {
    DecodeBase64 = decodeBase64,
    DecompressString = function(data)
        return decompressZlib(data)
    end,
}
Enum = { CompressionMethod = { Zlib = 1 }, UIMapType = { Zone = 3 } }
UNKNOWN = "Unknown"
function canaccessvalue()
    return true
end
function GetFramerate()
    return 60
end
function geterrorhandler()
    return function(err)
        error(err, 0)
    end
end
C_SpellBook = { IsSpellKnown = function() return false end }
C_Spell = { IsSpellUsable = function() return false end }
C_MountJournal = {
    GetMountIDs = function() return {} end,
    GetMountInfoByID = function() return nil end,
}
function CreateVector2D(x, y)
    return {
        x = x,
        y = y,
        GetXY = function(self)
            return self.x, self.y
        end,
    }
end

local combatOn = false
function InCombatLockdown()
    return combatOn
end
function GetTime()
    return 1000
end
function GetServerTime()
    return 1000
end
function UnitFactionGroup()
    return "Alliance"
end
function UnitLevel()
    return 25
end
function UnitClass()
    return "Warrior", "WARRIOR", 1
end
function UnitRace()
    return "Human", "Human", 1
end
function GetUnitSpeed()
    return 0, 7
end

-- Zone boxes match the live UiMapAssignment yards used by the other route tests.
local ZONE_BOX = {
    [1414] = { -11733, 17066, -19733, 10133, 1 },
    [1415] = { -16000, 16000, -21333, 10666, 0 },
    [1429] = { -10254, -7940, -1935, 1535, 0 },
    [1439] = { 3967, 8333, -3608, 2942, 1 },
    [1440] = { 829, 4673, -4067, 1700, 1 },
    [1442] = { -340, 2917, -1637, 3246, 1 },
    [1453] = { -9154, -7996, -15, 1723, 0 },
}

local function boxOf(map)
    return ZONE_BOX[map]
end

local function worldFromMap(map, x, y)
    local b = boxOf(map)
    if not b then
        return nil
    end
    local wx = b[2] - y * (b[2] - b[1])
    local wy = b[4] - x * (b[4] - b[3])
    return b[5], wx, wy
end

local function mapFromWorld(map, wx, wy)
    local b = boxOf(map)
    if not b then
        return nil
    end
    local y = (b[2] - wx) / (b[2] - b[1])
    local x = (b[4] - wy) / (b[4] - b[3])
    return x, y
end

local function zoneForWorld(inst, wx, wy)
    for map, b in pairs(ZONE_BOX) do
        if b[5] == inst and map ~= 1414 and map ~= 1415 then
            local x, y = mapFromWorld(map, wx, wy)
            if x and y and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
                return map, x, y
            end
        end
    end
    local continent = (inst == 1) and 1414 or 1415
    local x, y = mapFromWorld(continent, wx, wy)
    return continent, x, y
end

C_Map = {
    GetWorldPosFromMapPos = function(m, v)
        local inst, wx, wy = worldFromMap(m, v.x, v.y)
        if not inst then
            return nil
        end
        return inst, { x = wx, y = wy, GetXY = function(s) return s.x, s.y end }
    end,
    GetMapPosFromWorldPos = function(c, w, m)
        local wx, wy = w.x, w.y
        if m then
            local x, y = mapFromWorld(m, wx, wy)
            if not x then
                return nil
            end
            return m, { x = x, y = y, GetXY = function(s) return s.x, s.y end }
        end
        local map, x, y = zoneForWorld(c, wx, wy)
        return map, { x = x, y = y, GetXY = function(s) return s.x, s.y end }
    end,
    GetMapInfo = function(m)
        return { mapID = m, name = "map", mapType = 3, parentMapID = (ZONE_BOX[m] and ZONE_BOX[m][5] == 1) and 1414 or 1415 }
    end,
}

local frames = {}
function CreateFrame()
    local f = { _scripts = {}, _events = {} }
    function f:RegisterEvent(e) self._events[e] = true end
    function f:UnregisterEvent(e) self._events[e] = nil end
    function f:SetScript(what, fn) self._scripts[what] = fn end
    frames[#frames + 1] = f
    return f
end

local timers = {}
C_Timer = {
    After = function(_, fn)
        timers[#timers + 1] = fn
    end,
}

local function drain(limit)
    limit = limit or 40000
    local n = 0
    while #timers > 0 and n < limit do
        local fn = table.remove(timers, 1)
        fn()
        n = n + 1
    end
    return n
end

local function waitUntil(pred, limit)
    local n = 0
    while not pred() and n < (limit or 80000) do
        if #timers == 0 then
            -- A finished search can arm the next timer from a callback; give the
            -- queue one more drain before deciding the walk is still pending.
            if pred() then
                return
            end
            if #timers == 0 then
                break
            end
        end
        drain(80)
        n = n + 80
    end
end

local QM = { NAV = {} }
local function loadFile(rel)
    local chunk, err = loadfile(ROOT .. "/" .. rel)
    if not chunk then
        error(rel .. ": " .. tostring(err))
    end
    local okLoad, loadErr = pcall(chunk, "Questmeister", QM)
    if not okLoad then
        error(rel .. " runtime: " .. tostring(loadErr))
    end
end

local toc = {}
for line in io.lines(ROOT .. "/Questmeister.toc") do
    line = line:gsub("\r", "")
    if line:match("^Routing/SPF") or line == "Routing/SPFAdapter.lua"
        or line == "Routing/TravelTime.lua" or line == "Routing/WalkPolyline.lua" then
        toc[#toc + 1] = line
    end
end
ok(#toc > 70, "toc lists the walk engine, adapter, travel cache, and walk polyline")
loadFile("Route.lua")
loadFile("Solver.lua")
for _, rel in ipairs(toc) do
    loadFile(rel)
end

ok(QM.WalkPolyline and QM.WalkPolyline.Points, "walk polyline cache is on the Questmeister private table")
ok(QM.SPFAdapter and QM.SPFAdapter.ToMap, "adapter converts walk points onto a uiMap")
ok(QM.Route and QM.Route.Build, "shared route object is loaded")

local Walk = QM.WalkPolyline
local Adapter = QM.SPFAdapter
local Route = QM.Route

local redraws = 0
QM.NAV.PK = { Draw = function() redraws = redraws + 1 end }
QM.NAV.MM = { update = function() redraws = redraws + 1 end }

local EK_FROM = { continent = 0, x = -9459, y = 43, wx = -9459, wy = 43, wi = 0, map = 1429 }
local EK_TO = { continent = 0, x = -8840.56, y = 489.7, wx = -8840.56, wy = 489.7, wi = 0, map = 1453 }
local KAL_FROM = { continent = 1, x = 6341.38, y = 557.68, wx = 6341.38, wy = 557.68, wi = 1, map = 1439 }
local KAL_TO = { continent = 1, x = 2827.34, y = -289.24, wx = 2827.34, wy = -289.24, wi = 1, map = 1440 }

local function fillMap(p)
    local x, y = mapFromWorld(p.map, p.wx, p.wy)
    p.x, p.y = x, y
    return p
end
fillMap(EK_FROM)
fillMap(EK_TO)
fillMap(KAL_FROM)
fillMap(KAL_TO)

-- Pending: first lookup keeps the caller on the previous geometry.
do
    local pts, why = Walk.Points(EK_FROM, EK_TO)
    ok(pts == nil and (why == "pending" or why == "walk"),
       "first EK lookup is pending or already walking (" .. tostring(why) .. ")")
end

waitUntil(function()
    local pts = Walk.Points(EK_FROM, EK_TO)
    return pts ~= nil
end)
local ekPts, ekWhy, ekYards = Walk.Points(EK_FROM, EK_TO)
ok(ekPts and #ekPts > 2, "EK Goldshire to Stormwind walk has more than two points (" .. tostring(ekPts and #ekPts) .. ")")
ok(ekWhy == "walk" and type(ekYards) == "number" and ekYards > 800,
   "EK walk yards follow the road (" .. tostring(ekYards) .. ")")

local requests = 0
local realRequest = Adapter.RequestPath
Adapter.RequestPath = function(...)
    requests = requests + 1
    return realRequest(...)
end
local ekAgain = Walk.Points(EK_FROM, EK_TO)
ok(ekAgain and #ekAgain == #ekPts, "cached EK polyline is reused")
ok(requests == 0, "a cache hit does not search again")
ok(ekAgain ~= ekPts and ekAgain[1] ~= ekPts[1], "a cache hit returns a fresh polyline copy")
ekAgain[1].x = -1
ekAgain[#ekAgain].wx = 0
local ekThird = Walk.Points(EK_FROM, EK_TO)
ok(ekThird and ekThird[1].x ~= -1 and ekThird[#ekThird].wx ~= 0,
   "mutating a returned polyline does not rewrite the cache")
Adapter.RequestPath = realRequest

local zonePts = Walk.ToMap(ekPts, 1429)
ok(zonePts and #zonePts == #ekPts, "EK walk converts onto the Elwynn map")
local inside = 0
for i = 1, #(zonePts or {}) do
    local p = zonePts[i]
    if p and type(p.x) == "number" and type(p.y) == "number" then
        inside = inside + 1
    end
    ok(p and p.wx and p.wy and p.wi == 0, "converted EK point " .. i .. " keeps world yards")
    if i >= 3 then
        break
    end
end
ok(inside >= 3, "converted EK points have zone fractions")
local continentPts = Walk.ToMap(ekPts, 1415)
ok(continentPts and continentPts[1] and continentPts[1].map == 1415
   and type(continentPts[1].x) == "number" and type(continentPts[1].y) == "number",
   "EK walk converts onto the Eastern Kingdoms continent map")

-- A walk point projected just past the destination map must keep its world yards.
local off = {
    map = 1453, x = 1.02, y = 0.50,
    wx = EK_TO.wx, wy = EK_TO.wy, wi = 0, continent = 0,
}
local offWorld = Walk.ToWorld({ off })
local _, offWx, offWy = worldFromMap(1453, 1.02, 0.50)
local _, badWx, badWy = worldFromMap(1453, 0.0102, 0.50)
ok(offWorld and offWorld[1] and math.abs(offWorld[1].wx - offWx) < 1
   and math.abs(offWorld[1].wy - offWy) < 1
   and math.abs(offWorld[1].wy - badWy) > 10,
   "an off-map fraction converts as a fraction, not as a percentage")
local _, pctWx, pctWy = worldFromMap(1429, 0.42, 0.65)
local pct = { map = 1429, x = 42, y = 65 }
local pctWorld = Walk.ToWorld({ pct })
ok(pctWorld and pctWorld[1] and math.abs(pctWorld[1].wx - pctWx) < 1
   and math.abs(pctWorld[1].wy - pctWy) < 1,
   "0-100 map coordinates still convert as percentages")

-- Overlay redraw after the async search.
ok(redraws > 0, "async walk completion refreshes the map overlays (" .. tostring(redraws) .. ")")

-- Kalimdor multi-point road geometry.
Walk.Points(KAL_FROM, KAL_TO)
waitUntil(function()
    return Walk.Points(KAL_FROM, KAL_TO) ~= nil
end)
local kalPts = Walk.Points(KAL_FROM, KAL_TO)
ok(kalPts and #kalPts > 2, "Kalimdor Auberdine to Astranaar walk has more than two points ("
   .. tostring(kalPts and #kalPts) .. ")")
local kalZone = Walk.ToMap(kalPts, 1440)
ok(kalZone and #kalZone == #kalPts and kalZone[1].map == 1440,
   "Kalimdor walk converts onto the Ashenvale map")
ok(kalZone and type(kalZone[1].x) == "number" and type(kalZone[#kalZone].y) == "number",
   "Kalimdor zone conversion yields normalized map fractions")

-- Multi-stop chaining: player -> Goldshire area stop -> Stormwind.
local MID = { continent = 0, x = -9200, y = 200, wx = -9200, wy = 200, wi = 0, map = 1429, title = "mid" }
fillMap(MID)
local chained, chainWhy = Walk.Chain(EK_FROM, { MID, EK_TO })
if not chained then
    waitUntil(function()
        Walk.Points(EK_FROM, MID)
        Walk.Points(MID, EK_TO)
        chained, chainWhy = Walk.Chain(EK_FROM, { MID, EK_TO })
        return chained ~= nil
    end)
    chained, chainWhy = Walk.Chain(EK_FROM, { MID, EK_TO })
end
ok(chained and #chained > 4, "multi-stop chain has road points through both legs ("
   .. tostring(chained and #chained) .. ", " .. tostring(chainWhy) .. ")")
ok(chained and chained[#chained] and chained[#chained].stop, "the chained walk ends on the last stop")

-- Route.Apply uses the cached polyline instead of a two-point fallback.
local fallback = {
    { map = 1429, x = EK_FROM.x, y = EK_FROM.y, wx = EK_FROM.wx, wy = EK_FROM.wy, wi = 0 },
    { map = 1453, x = EK_TO.x, y = EK_TO.y, wx = EK_TO.wx, wy = EK_TO.wy, wi = 0, stop = true },
}
local route = Route.Build(EK_FROM, {
    { map = 1453, x = EK_TO.x, y = EK_TO.y, wx = EK_TO.wx, wy = EK_TO.wy, wi = 0, title = "Stormwind", stop = true },
}, { idx = 1, path = fallback, how = "direct", yards = 700 })
ok(route.legs[1].pts and #route.legs[1].pts > 2,
   "the shared route draws the cached walking polyline (" .. tostring(route.legs[1].pts and #route.legs[1].pts) .. ")")
local left = Route.RemainingPoints(route, false)
ok(#left > 2, "remaining points keep the walking polyline")

-- Live ends keep map fractions and world yards together. A 0.001 map shift is
-- a few yards, so the quantized cache slot still hits.
local liveFrom = { map = 1429, x = EK_FROM.x + 0.001, y = EK_FROM.y, wi = 0 }
local liveTo = { map = 1453, x = EK_TO.x, y = EK_TO.y + 0.001, wi = 0, title = "Stormwind", stop = true }
local _, liveFromWx, liveFromWy = worldFromMap(liveFrom.map, liveFrom.x, liveFrom.y)
local _, liveToWx, liveToWy = worldFromMap(liveTo.map, liveTo.x, liveTo.y)
liveFrom.wx, liveFrom.wy = liveFromWx, liveFromWy
liveTo.wx, liveTo.wy = liveToWx, liveToWy
local snapped = Route.Build(liveFrom, { liveTo }, { idx = 1, path = fallback, how = "direct", yards = 700 })
local snapPts = snapped.legs[1].pts
ok(snapPts and #snapPts > 2, "the live-end route still uses the cached walking polyline")
ok(snapPts and snapPts[1] and math.abs((snapPts[1].x or 0) - liveFrom.x) < 0.0001
   and math.abs((snapPts[1].wx or 0) - liveFromWx) < 1,
   "the drawn start keeps the live map fraction and world yards together")
ok(snapPts and snapPts[#snapPts] and math.abs((snapPts[#snapPts].y or 0) - liveTo.y) < 0.0001
   and math.abs((snapPts[#snapPts].wy or 0) - liveToWy) < 1,
   "the drawn end keeps the live map fraction and world yards together")

-- Fractions-only ends: world yards must be rebuilt from the rewritten map position.
local seeded = {
    from = { map = 1429, x = EK_FROM.x, y = EK_FROM.y, wx = EK_FROM.wx, wy = EK_FROM.wy, wi = 0 },
    legs = { {
        mode = "walk",
        from = { map = 1429, x = EK_FROM.x, y = EK_FROM.y, wx = EK_FROM.wx, wy = EK_FROM.wy, wi = 0 },
        to = { map = 1453, x = EK_TO.x, y = EK_TO.y, wx = EK_TO.wx, wy = EK_TO.wy, wi = 0, title = "Stormwind", stop = true },
        pts = fallback,
    } },
}
ok(Walk.Apply(seeded), "seeded route applies the cached walk")
seeded.from.x, seeded.from.y = liveFrom.x, liveFrom.y
seeded.from.wx, seeded.from.wy, seeded.from.wi, seeded.from.continent = nil, nil, nil, nil
seeded.legs[1].to.x, seeded.legs[1].to.y = liveTo.x, liveTo.y
seeded.legs[1].to.wx, seeded.legs[1].to.wy, seeded.legs[1].to.wi, seeded.legs[1].to.continent = nil, nil, nil, nil
ok(Walk.Apply(seeded), "fraction-only ends still apply the cached walk")
local fracPts = seeded.legs[1].pts
ok(fracPts and fracPts[1] and math.abs((fracPts[1].x or 0) - liveFrom.x) < 0.0001
   and math.abs((fracPts[1].wx or 0) - liveFromWx) < 1,
   "a fraction-only start rebuilds world yards from the rewritten map position")
ok(fracPts and fracPts[#fracPts] and math.abs((fracPts[#fracPts].y or 0) - liveTo.y) < 0.0001
   and math.abs((fracPts[#fracPts].wy or 0) - liveToWy) < 1,
   "a fraction-only end rebuilds world yards from the rewritten map position")
local cachedAfterSnap = Walk.Points(EK_FROM, EK_TO)
ok(cachedAfterSnap and ekPts and math.abs((cachedAfterSnap[1].wy or 0) - (ekPts[1].wy or 0)) < 1
   and math.abs((cachedAfterSnap[1].wy or 0) - liveFromWy) > 1,
   "snapping a live route does not rewrite the cached start yards")

local town = { map = 1429, x = MID.x, y = MID.y, wx = MID.wx, wy = MID.wy, wi = 0, title = "mid", stop = true }
local storm = { map = 1453, x = EK_TO.x, y = EK_TO.y, wx = EK_TO.wx, wy = EK_TO.wy, wi = 0, title = "Stormwind", stop = true }
local multi = Route.Build(EK_FROM, { town, storm }, { idx = 1, path = fallback, how = "direct", yards = 200 })
local multiLeft = Route.RemainingPoints(multi, false)
ok(#multiLeft > 4, "multi-stop remaining points chain walking legs (" .. tostring(#multiLeft) .. ")")
ok(multiLeft[#multiLeft] and (multiLeft[#multiLeft].title == "Stormwind"
   or (multiLeft[#multiLeft].wx and math.abs(multiLeft[#multiLeft].wx - EK_TO.wx) < 2)),
   "the chained remaining points end at the last stop")

-- Combat: keep previous geometry and do not search.
Walk.Reset()
combatOn = true
local combatPts, combatWhy = Walk.Points(EK_FROM, EK_TO)
ok(combatPts == nil and combatWhy == "combat", "combat keeps the previous geometry")
local combatRoute = Route.Build(EK_FROM, { storm }, { idx = 1, path = fallback, how = "direct", yards = 700 })
ok(combatRoute.legs[1].pts == fallback or (combatRoute.legs[1].pts and #combatRoute.legs[1].pts == 2),
   "combat route build keeps the previous two-point geometry")
combatOn = false

-- Unreachable / cross-continent: previous geometry stays.
local other = { continent = 1, x = 6341.38, y = 557.68, wx = 6341.38, wy = 557.68, wi = 1, map = 1439 }
fillMap(other)
local farPts, farWhy = Walk.Points(EK_FROM, other)
ok(farPts == nil and farWhy == "invalid", "a cross-continent leg keeps the previous geometry")

local savedRequest = Adapter.RequestPath
Adapter.RequestPath = function(_, _, _, callback)
    callback(nil, "unreachable")
    return nil, "unreachable"
end
Walk.Reset()
local miss, missWhy = Walk.Points(EK_FROM, EK_TO)
waitUntil(function()
    local pts, why = Walk.Points(EK_FROM, EK_TO)
    return pts == nil and why == "unreachable"
end)
miss, missWhy = Walk.Points(EK_FROM, EK_TO)
ok(miss == nil and missWhy == "unreachable", "an unreachable walk keeps the previous geometry")
Adapter.RequestPath = savedRequest

-- Gerenzo trail: walking legs still visit 66.4, 37.7 before 63.9, 39.9.
do
    local from = { map = 1442, x = 0.64, y = 0.50 }
    local _, wx, wy = worldFromMap(1442, from.x, from.y)
    from.wx, from.wy, from.wi = wx, wy, 1
    local goal = { map = 1442, x = 0.639, y = 0.399, title = "Gerenzo", stop = true }
    local _, gx, gy = worldFromMap(1442, goal.x, goal.y)
    goal.wx, goal.wy, goal.wi = gx, gy, 1
    local via = QM.Solver.gerenzoVia(from, goal)
    ok(via and math.abs(via.x - 0.664) < 0.001 and math.abs(via.y - 0.377) < 0.001,
       "Gerenzo still inserts the Cragpool Lake trail start")
    Adapter.RequestPath = function(a, b, _, callback)
        callback({
            points = {
                { wx = a.x, wy = a.y, wi = a.continent, continent = a.continent, x = a.x, y = a.y, map = a.continent },
                { wx = (a.x + b.x) / 2, wy = (a.y + b.y) / 2 + 40, wi = a.continent, continent = a.continent,
                  x = (a.x + b.x) / 2, y = (a.y + b.y) / 2 + 40, map = a.continent },
                { wx = b.x, wy = b.y, wi = b.continent, continent = b.continent, x = b.x, y = b.y, map = b.continent },
            },
            yards = 120,
        })
    end
    Walk.Reset()
    local gerenzoPts = Walk.Leg(from, goal)
    ok(gerenzoPts and #gerenzoPts >= 4, "Gerenzo walking geometry stitches both trail legs")
    local sawTrail, sawGoal = false, false
    for i = 1, #(gerenzoPts or {}) do
        local p = gerenzoPts[i]
        if p.map == 1442 and p.x and math.abs(p.x - 0.664) < 0.01 and math.abs(p.y - 0.377) < 0.01 then
            sawTrail = true
        end
        if p.map == 1442 and p.x and math.abs(p.x - 0.639) < 0.01 and math.abs(p.y - 0.399) < 0.01 then
            sawGoal = true
        end
    end
    ok(sawTrail, "the walking route still visits the trail start at 66.4, 37.7")
    ok(sawGoal, "the walking route still ends at Gerenzo 63.9, 39.9")
    Adapter.RequestPath = savedRequest
end

-- Blue styling stays on the existing route-dot colors, sizes, and textures.
local picker = readAll(ROOT .. "/Picker.lua") or ""
local minimap = readAll(ROOT .. "/Minimap.lua") or ""
local layer = readAll(ROOT .. "/RouteLayer.lua") or ""
ok(picker:find("PK.TEX_DOT = \"Interface\\\\AddOns\\\\Questmeister\\\\media\\\\qm-dot\"", 1, true)
   or picker:find('PK.TEX_DOT = "Interface\\AddOns\\Questmeister\\media\\qm-dot"', 1, true),
   "world-map route dots keep the qm-dot texture")
ok(picker:find("PK.DOT_STEP = 14", 1, true) ~= nil, "world-map route dots keep 14 px spacing")
ok(picker:find("PK.FADE_FROM = 0.6", 1, true) ~= nil, "world-map route dots keep the picked fill fade")
ok(layer:find("RL.DOT_FILL = { 124 / 255, 200 / 255, 255 / 255, 1 }", 1, true) ~= nil,
   "world-map route dots keep the blue fill")
ok(layer:find("RL.DOT_EDGE = { 10 / 255, 20 / 255, 36 / 255, 1 }", 1, true) ~= nil,
   "world-map route dots keep the dark edge")
ok(minimap:find("MM.COLOR = { 0.35, 0.85, 0.95 }", 1, true) ~= nil,
   "minimap route dots keep the blue color")
ok(minimap:find("MM.SPACING_PX = 12", 1, true) ~= nil, "minimap route dots keep 12 px spacing")
ok(minimap:find("MM.TEX_DOT", 1, true) ~= nil and minimap:find("qm-dot", 1, true) ~= nil,
   "minimap route dots keep the qm-dot texture")

local tocText = readAll(ROOT .. "/Questmeister.toc") or ""
ok(tocText:find("## Version: 0.3.5.1", 1, true) ~= nil, "toc version stays 0.3.5.1")
ok(tocText:find("Routing/WalkPolyline.lua", 1, true) ~= nil, "toc loads WalkPolyline.lua")

io.write(string.format("%d passed, %d failed\n", passed, failed))
if failed > 0 then
    os.exit(1)
end
