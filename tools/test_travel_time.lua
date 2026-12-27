-- Cached walk travel times for optimizer XP/min, Zone Feed, and trip order.
-- Straight-line fallback while a search is pending, in combat, or unreachable.
-- Usage: lua5.1 tools/test_travel_time.lua <repo>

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
    return 20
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
    while not pred() and n < (limit or 40000) do
        drain(40)
        n = n + 40
        if #timers == 0 and not pred() then
            break
        end
    end
end

local QM = {}
QM.Logic = {}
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
    if line:match("^Routing/SPF") or line == "Routing/SPFAdapter.lua" or line == "Routing/TravelTime.lua" then
        toc[#toc + 1] = line
    end
end
ok(#toc > 70, "toc lists the walk engine, adapter, and travel cache")
loadFile("Core/Events.lua")
loadFile("Core/Bus.lua")
for _, rel in ipairs(toc) do
    loadFile(rel)
end
loadFile("Logic/Learn.lua")
loadFile("Logic/Estimate.lua")
loadFile("Logic/Bundles.lua")

ok(QM.TravelTime and QM.TravelTime.Seconds, "travel cache is on the Questmeister private table")
ok(QM.SPFAdapter and QM.SPFAdapter.BatchWalkCosts, "adapter batch walk costs are available")
QM.TravelTime.Bind()
ok(QM.Logic.Estimate.WalkMinutes == QM.TravelTime.WalkMinutes, "optimizer estimator reads the travel cache")

local Travel = QM.TravelTime
local E = QM.Logic.Estimate

-- Menethil Harbor: a road stop slightly farther in a straight line, and a water
-- stop that looks closer until the walk around the coast is counted.
local ORIGIN = { continent = 0, x = -3792.26, y = -783.29, world = { instance = 0, wx = -3792.26, wy = -783.29 } }
local ROAD = { continent = 0, x = -3480, y = -960, world = { instance = 0, wx = -3480, wy = -960 } }
local WATER = { continent = 0, x = -4100, y = -950, world = { instance = 0, wx = -4100, wy = -950 } }

local function yards(a, b)
    local dx, dy = a.world.wx - b.world.wx, a.world.wy - b.world.wy
    return math.sqrt(dx * dx + dy * dy)
end
ok(yards(ORIGIN, WATER) < yards(ORIGIN, ROAD),
   "water stop is closer in a straight line than the road stop")

local function ctx()
    return {
        level = 20, xp = 0, xpMax = E.LEVEL_XP[20], rested = 0,
        position = ORIGIN, uiMapId = 1437, cells = {},
        who = { char = "char:1", talents = "0/0/0", class = "WARRIOR" },
        favor = {}, progress = {}, inLog = {}, complete = {}, completed = {}, hidden = {},
        facts = {}, rules = {}, travelFactor = function() return 1 end, deathRate = 0,
        legCache = {},
    }
end

local function turnInQuest(id, dest)
    return {
        questId = id, name = "Turn-in " .. id, level = 20, requiredLevel = 16, xp = 800,
        giver = dest, turnIn = dest, objectives = {},
    }
end

-- Pending: the first lookup returns nothing, and scoring keeps the straight line.
do
    Travel.Reset()
    local c = ctx()
    local pendingHow
    local m, how = E.Leg(ORIGIN, WATER, c)
    pendingHow = how
    ok(how == "world", "pending walk leaves the optimizer on the straight-line leg (" .. tostring(how) .. ")")
    ok(m > 0, "pending straight-line minutes are positive")
    local qRoad = turnInQuest(1, ROAD)
    local qWater = turnInQuest(2, WATER)
    c.inLog[1], c.inLog[2] = true, true
    c.complete[1], c.complete[2] = true, true
    c.facts[1], c.facts[2] = qRoad, qWater
    c.legCache = {}
    local sRoad = E.Quest(qRoad, c)
    c.legCache = {}
    local sWater = E.Quest(qWater, c)
    ok(sWater.xpPerMin > sRoad.xpPerMin,
       "while pending, the straight-line-close water turn-in scores higher XP/min")
    ok(pendingHow == "world", "pending optimizer leg stays a straight-line guess")
end

-- Drain the queued searches and score again with real walk times.
do
    waitUntil(function()
        return Travel.Seconds(ORIGIN, ROAD) ~= nil and Travel.Seconds(ORIGIN, WATER) ~= nil
    end)
    drain()
    local roadSec = Travel.Seconds(ORIGIN, ROAD)
    local waterSec = Travel.Seconds(ORIGIN, WATER)
    ok(type(roadSec) == "number" and type(waterSec) == "number",
       "real walk seconds arrive for both stops (" .. tostring(roadSec) .. ", " .. tostring(waterSec) .. ")")
    ok(waterSec > roadSec * 3, "the water stop takes much longer to walk than the road stop")

    local c = ctx()
    local mRoad, howRoad = E.Leg(ORIGIN, ROAD, c)
    c.legCache = {}
    local mWater, howWater = E.Leg(ORIGIN, WATER, c)
    ok(howRoad == "walk" and howWater == "walk", "optimizer legs switch to walk time after the search")
    ok(mWater > mRoad, "walk minutes to the water stop exceed the road stop")

    local qRoad = turnInQuest(1, ROAD)
    local qWater = turnInQuest(2, WATER)
    c.inLog[1], c.inLog[2] = true, true
    c.complete[1], c.complete[2] = true, true
    c.facts[1], c.facts[2] = qRoad, qWater
    c.legCache = {}
    local sRoad = E.Quest(qRoad, c)
    c.legCache = {}
    local sWater = E.Quest(qWater, c)
    ok(sRoad.xpPerMin > sWater.xpPerMin,
       string.format("close road turn-in scores higher XP/min than the straight-line-close water stop (%.1f vs %.1f)",
           sRoad.xpPerMin, sWater.xpPerMin))

    -- Cache hit: a second lookup does not start another batch.
    local calls = 0
    local realBatch = QM.SPFAdapter.BatchWalkCosts
    QM.SPFAdapter.BatchWalkCosts = function(...)
        calls = calls + 1
        return realBatch(...)
    end
    local again = Travel.Seconds(ORIGIN, ROAD)
    drain()
    ok(again == roadSec and calls == 0, "steady-state cache hit does not search again")
    QM.SPFAdapter.BatchWalkCosts = realBatch
end

-- Combat lockdown: no search, straight-line fallback, no error.
do
    Travel.Reset()
    combatOn = true
    local c = ctx()
    local okCall, err = pcall(function()
        local _, how = E.Leg(ORIGIN, ROAD, c)
        ok(how == "world", "combat keeps the optimizer on the straight-line leg")
        local sec, reason = Travel.Seconds(ORIGIN, ROAD)
        ok(sec == nil and reason == "combat", "combat travel lookup reports combat")
    end)
    drain()
    ok(okCall, "combat travel lookup does not raise (" .. tostring(err) .. ")")
    combatOn = false
end

-- Unreachable: adapter returns false, scoring stays on the straight line.
do
    Travel.Reset()
    local realBatch = QM.SPFAdapter.BatchWalkCosts
    QM.SPFAdapter.BatchWalkCosts = function(_, targets, _, callback)
        local costs = {}
        for i = 1, #targets do
            costs[i] = false
        end
        callback(costs)
    end
    local c = ctx()
    E.Leg(ORIGIN, ROAD, c)
    drain()
    c.legCache = {}
    local _, how = E.Leg(ORIGIN, ROAD, c)
    ok(how == "world", "unreachable walk keeps the straight-line optimizer leg")
    local sec, reason = Travel.Seconds(ORIGIN, ROAD)
    ok(sec == nil and reason == "unreachable", "unreachable lookup reports unreachable")
    QM.SPFAdapter.BatchWalkCosts = realBatch
end

-- Zone Feed travel minutes: fallback first, then the cached walk.
do
    Travel.Reset()
    QM.ZF = QM.ZF or {}
    -- Minimal Zone Feed travel reader using the same cache the live Zone Feed calls.
    local function zfMinutes(from, to, fallback)
        local walked = Travel.Minutes(from, to)
        if type(walked) == "number" then
            return walked, "walk"
        end
        return fallback, "same continent"
    end
    local straight = 0.5 + yards(ORIGIN, WATER) / 450
    local m1, how1 = zfMinutes(ORIGIN, WATER, straight)
    ok(how1 == "same continent" and math.abs(m1 - straight) < 1e-9,
       "Zone Feed keeps the straight-line minutes while the walk is pending")
    waitUntil(function()
        return Travel.Seconds(ORIGIN, WATER) ~= nil
    end)
    drain()
    local m2, how2 = zfMinutes(ORIGIN, WATER, straight)
    ok(how2 == "walk" and m2 > straight, "Zone Feed switches to the real walk minutes once they arrive")
end

-- Trip order: nearest-neighbour by walk time, not by straight-line yards.
do
    Travel.Reset()
    QM.NAV = {
        yards = function(a, b)
            if a.world and b.world and a.world.instance == b.world.instance then
                return yards(a, b)
            end
            return nil
        end,
        fillWorld = function() end,
    }
    QM.ZF = { RUN_YARDS_PER_MIN = 450, OTHER_CONTINENT_MIN = 22 }
    QM.asNumber = tonumber
    QM.db = function() return { settings = {} } end
    QM.log = function() end
    QM.pcallVal = function(fn, ...) if type(fn) ~= "function" then return nil end local okk, v = pcall(fn, ...) if okk then return v end end
    QM.public = function(v) return v end
    QM.questGiverStop = function() end
    QM.questLogButtons = function() return {} end
    QM.questMapPoiStop = function() end
    QM.questReadyForTurnIn = function() return false end
    QM.readLiveQuestLog = function() return {} end
    QM.setQuestLogSelectedID = function() end
    QM.settingOn = function() return true end
    QM.turnInStopFor = function() end
    -- Load Navigation on top of the stubs; TravelTime stays the live cache.
    local navChunk = assert(loadfile(ROOT .. "/Navigation.lua"))
    local loaded = pcall(navChunk, "Questmeister", QM)
    ok(loaded and QM.NAV and QM.NAV.order, "Navigation loads with the travel cache")

    local anchor = { continent = 0, x = ORIGIN.x, y = ORIGIN.y, wx = ORIGIN.x, wy = ORIGIN.y, wi = 0,
                     world = ORIGIN.world, seq = 3, map = 1437 }
    local water = { continent = 0, x = WATER.x, y = WATER.y, wx = WATER.x, wy = WATER.y, wi = 0,
                    world = WATER.world, seq = 2, map = 1437 }
    local road = { continent = 0, x = ROAD.x, y = ROAD.y, wx = ROAD.x, wy = ROAD.y, wi = 0,
                   world = ROAD.world, seq = 1, map = 1437 }

    -- Pending order uses straight-line yards: water is closer, so it comes second.
    local pending = QM.NAV.order({ water, road, anchor })
    ok(pending[1] == anchor and pending[2] == water,
       "pending trip order follows straight-line yards (water before road)")

    waitUntil(function()
        return Travel.Seconds(anchor, water) ~= nil and Travel.Seconds(anchor, road) ~= nil
            and Travel.Seconds(water, road) ~= nil
    end)
    drain()
    local ordered = QM.NAV.order({ water, road, anchor })
    ok(ordered[1] == anchor and ordered[2] == road and ordered[3] == water,
       "trip order prefers the road stop once real walk costs arrive")
    local walkMin = QM.NAV.minutes(anchor, road)
    local waterMin = QM.NAV.minutes(anchor, water)
    ok(type(walkMin) == "number" and waterMin > walkMin, "trip minutes use the cached walk costs")
end

io.write(string.format("%d passed, %d failed\n", passed, failed))
if failed > 0 then
    os.exit(1)
end
