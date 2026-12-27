-- Embedded walk grid and adapter: private namespace, EK/Kalimdor routes, combat fallback.
-- Usage: lua5.1 tools/test_spf_adapter.lua <repo>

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

-- Headless Lua (no CreateFrame) still needs Boot.lua to install client stand-ins.
do
    local script = os.tmpname() .. ".lua"
    local out = os.tmpname()
    local f = assert(io.open(script, "wb"))
    f:write(string.format([[
local ROOT = %q
local QM = {}
local chunk, err = loadfile(ROOT .. "/Routing/SPF/Boot.lua")
if not chunk then io.stderr:write(tostring(err) .. "\n"); os.exit(1) end
local ran, loadErr = pcall(chunk, "Questmeister", QM)
if not ran then io.stderr:write(tostring(loadErr) .. "\n"); os.exit(1) end
local function need(cond, msg)
    if not cond then io.stderr:write(msg .. "\n"); os.exit(1) end
end
need(type(CreateFrame) ~= "function", "headless run unexpectedly has CreateFrame")
need(type(UNKNOWN) == "string", "headless Boot.lua did not set UNKNOWN")
need(type(canaccessvalue) == "function", "headless Boot.lua did not set canaccessvalue")
need(type(GetUnitSpeed) == "function", "headless Boot.lua did not set GetUnitSpeed")
need(type(GetServerTime) == "function", "headless Boot.lua did not set GetServerTime")
need(type(GetFramerate) == "function", "headless Boot.lua did not set GetFramerate")
need(type(geterrorhandler) == "function", "headless Boot.lua did not set geterrorhandler")
need(type(UnitFactionGroup) == "function", "headless Boot.lua did not set UnitFactionGroup")
need(type(UnitClass) == "function", "headless Boot.lua did not set UnitClass")
need(type(UnitRace) == "function", "headless Boot.lua did not set UnitRace")
need(type(UnitLevel) == "function", "headless Boot.lua did not set UnitLevel")
need(type(C_SpellBook) == "table" and type(C_SpellBook.IsSpellKnown) == "function", "headless Boot.lua did not set C_SpellBook")
need(type(C_Spell) == "table" and type(C_Spell.IsSpellUsable) == "function", "headless Boot.lua did not set C_Spell")
need(type(C_MountJournal) == "table" and type(C_MountJournal.GetMountIDs) == "function", "headless Boot.lua did not set C_MountJournal")
need(type(Enum) == "table" and type(Enum.CompressionMethod) == "table" and Enum.CompressionMethod.Zlib == 1, "headless Boot.lua did not set Enum.CompressionMethod")
need(type(Enum.UIMapType) == "table" and Enum.UIMapType.Zone == 3, "headless Boot.lua did not set Enum.UIMapType")
need(type(CreateVector2D) == "function", "headless Boot.lua did not set CreateVector2D")
io.write("HEADLESS_OK\n")
]], ROOT))
    f:close()
    local cmd = string.format('lua5.1 "%s" >"%s" 2>&1', script, out)
    local rc = os.execute(cmd)
    local text = readAll(out) or ""
    os.remove(script)
    os.remove(out)
    ok((rc == 0 or rc == true) and text:find("HEADLESS_OK", 1, true),
       "headless Boot.lua installs client stand-ins (" .. text:gsub("%s+$", "") .. ")")
end

local bootSrc = readAll(ROOT .. "/Routing/SPF/Boot.lua") or ""
ok(bootSrc:find('if type(CreateFrame) ~= "function" then', 1, true) ~= nil,
   "Boot.lua gates client stand-ins on CreateFrame")
ok(not bootSrc:find("C_SpellBook = C_SpellBook or", 1, true)
   and not bootSrc:find("C_Spell = C_Spell or", 1, true)
   and not bootSrc:find("C_MountJournal = C_MountJournal or", 1, true)
   and not bootSrc:find("Enum = Enum or", 1, true),
   "Boot.lua does not assign Blizzard tables with `or {}`")

-- Base64 decode for packed walk-grid blocks.
local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local b64 = {}
for i = 1, #alphabet do
    b64[alphabet:sub(i, i)] = i - 1
end
local function decodeBase64(data)
    data = data:gsub("%s", ""):gsub("=", "")
    local out, n = {}, 0
    local buf, bits = 0, 0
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
    return 60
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

-- Client stand-ins the embedded engine reads. Boot.lua must leave these tables alone
-- when CreateFrame is a function.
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
function CreateVector2D(x, y)
    return {
        x = x,
        y = y,
        GetXY = function(self)
            return self.x, self.y
        end,
    }
end

local blizzardWrites = {}
local function trapTable(label, real)
    return setmetatable({}, {
        __index = real,
        __newindex = function(_, key)
            blizzardWrites[#blizzardWrites + 1] = label .. "." .. tostring(key)
        end,
        __metatable = "trapped",
    })
end

local realSpellBook = { IsSpellKnown = function() return false end }
local realSpell = { IsSpellUsable = function() return false end }
local realMountJournal = {
    GetMountIDs = function() return {} end,
    GetMountInfoByID = function() return nil end,
}
local realEnum = {
    CompressionMethod = { Zlib = 1 },
    UIMapType = { Zone = 3 },
}
C_SpellBook = trapTable("C_SpellBook", realSpellBook)
C_Spell = trapTable("C_Spell", realSpell)
C_MountJournal = trapTable("C_MountJournal", realMountJournal)
Enum = trapTable("Enum", realEnum)
realEnum.CompressionMethod = trapTable("Enum.CompressionMethod", realEnum.CompressionMethod)
realEnum.UIMapType = trapTable("Enum.UIMapType", realEnum.UIMapType)

local function isBlizzardGlobal(name)
    if name == "Enum" or name == "UNKNOWN" or name == "canaccessvalue" or name == "CreateVector2D"
        or name == "UIParent" or name == "geterrorhandler" or name == "CreateFrame" then
        return true
    end
    if name:match("^C_") or name:match("^CompactUnitFrame") or name:match("^EditMode") then
        return true
    end
    if name:match("^Unit[A-Z]") or name:match("^Get[A-Z]") then
        return true
    end
    return false
end

-- Loading Boot.lua as the real client would: CreateFrame exists, Blizzard tables exist.
do
    local writes = {}
    local env = {}
    setmetatable(env, {
        __index = function(_, key)
            return rawget(_G, key)
        end,
        __newindex = function(_, key, value)
            writes[#writes + 1] = key
            rawset(_G, key, value)
        end,
    })
    local gmeta = getmetatable(_G)
    setmetatable(_G, {
        __newindex = function(t, key, value)
            writes[#writes + 1] = "_G." .. tostring(key)
            rawset(t, key, value)
        end,
    })
    local chunk, err = loadfile(ROOT .. "/Routing/SPF/Boot.lua")
    ok(chunk ~= nil, "Boot.lua compiles for the client write trap (" .. tostring(err) .. ")")
    if chunk then
        setfenv(chunk, env)
        local QM = {}
        local ran, loadErr = pcall(chunk, "Questmeister", QM)
        ok(ran, "Boot.lua loads with CreateFrame present (" .. tostring(loadErr) .. ")")
    end
    if gmeta then
        setmetatable(_G, gmeta)
    else
        setmetatable(_G, nil)
    end
    local blizzard = {}
    for _, name in ipairs(writes) do
        local bare = name:match("^_G%.(.+)$") or name
        if isBlizzardGlobal(bare) then
            blizzard[#blizzard + 1] = name
        end
    end
    for _, name in ipairs(blizzardWrites) do
        blizzard[#blizzard + 1] = name
    end
    ok(#blizzard == 0, "client Boot.lua writes no Blizzard globals (" .. table.concat(blizzard, ", ") .. ")")
    ok(getmetatable(Enum) == "trapped" and getmetatable(C_SpellBook) == "trapped"
       and getmetatable(C_Spell) == "trapped" and getmetatable(C_MountJournal) == "trapped",
       "client Boot.lua leaves trapped Blizzard tables in place")
end

local function fire(event)
    for _, f in ipairs(frames) do
        if f._events[event] and f._scripts.OnEvent then
            f._scripts.OnEvent(f, event)
        end
    end
end

local function drain(limit)
    limit = limit or 20000
    local n = 0
    while #timers > 0 and n < limit do
        local fn = table.remove(timers, 1)
        fn()
        n = n + 1
    end
    return n
end

-- Mock the other addon's globals; the embedded engine must leave them alone.
ShortestPathForever = { API = { marker = "keep" }, loaded = true }
ShortestPathForeverPathData = { marker = "keep-grid" }
ShortestPathForeverDB = { marker = "keep-db" }

local QM = {}
local function loadList(files)
    for _, rel in ipairs(files) do
        local chunk, err = loadfile(ROOT .. "/" .. rel)
        if not chunk then
            error(rel .. ": " .. tostring(err))
        end
        local okLoad, loadErr = pcall(chunk, "Questmeister", QM)
        if not okLoad then
            error(rel .. " runtime: " .. tostring(loadErr))
        end
    end
end

local toc = {}
for line in io.lines(ROOT .. "/Questmeister.toc") do
    line = line:gsub("\r", "")
    if line:match("^Routing/SPF") then
        toc[#toc + 1] = line
    end
end
ok(#toc > 70, "toc lists the embedded engine files (" .. #toc .. ")")

local t0 = os.clock()
loadList(toc)
ok(os.clock() - t0 < 30, "embedded engine loads")
ok(#blizzardWrites == 0, "embedded engine load writes no fields on trapped Blizzard tables ("
   .. table.concat(blizzardWrites, ", ") .. ")")
ok(getmetatable(Enum) == "trapped" and getmetatable(C_SpellBook) == "trapped"
   and getmetatable(C_Spell) == "trapped" and getmetatable(C_MountJournal) == "trapped",
   "embedded engine load leaves trapped Blizzard tables in place")

ok(ShortestPathForever and ShortestPathForever.API and ShortestPathForever.API.marker == "keep",
   "mocked ShortestPathForever.API is unchanged")
ok(ShortestPathForeverPathData and ShortestPathForeverPathData.marker == "keep-grid",
   "mocked walk-grid global is unchanged")
ok(ShortestPathForeverDB and ShortestPathForeverDB.marker == "keep-db",
   "mocked saved-variables global is unchanged")
ok(QuestmeisterSPF and QuestmeisterSPF.Path and QuestmeisterSPF.Planner, "private namespace holds the engine")
ok(QuestmeisterWalkGrid and QuestmeisterWalkGrid[0] and QuestmeisterWalkGrid[1], "private walk grid has EK and Kalimdor")
ok(QM.SPFAdapter and QM.SPFAdapter.RequestPath, "adapter is on the Questmeister private table")
ok(rawget(_G, "ShortestPathForever") == ShortestPathForever, "engine did not replace the mocked addon table")

local Adapter = QM.SPFAdapter

local function waitFor(flag, limit)
    local n = 0
    while not flag.done and n < (limit or 30000) do
        drain(50)
        n = n + 50
        if #timers == 0 and not flag.done then
            -- Search may still be between slices; give the queue another pump.
            if QuestmeisterSPF.Path and QuestmeisterSPF.Path.after then
                -- timers should already hold the next pump
            end
            if #timers == 0 then
                break
            end
        end
    end
end

-- Eastern Kingdoms: Goldshire to Stormwind flight master.
do
    local flag = { done = false }
    Adapter.RequestPath(
        { continent = 0, x = -9459, y = 43 },
        { continent = 0, x = -8840.56, y = 489.7 },
        {},
        function(result, reason)
            flag.done = true
            flag.result, flag.reason = result, reason
        end)
    waitFor(flag)
    ok(flag.done and flag.result and flag.result.points and #flag.result.points > 2,
       "EK path returns geometry")
    ok(flag.result and flag.result.yards and flag.result.yards > 800 and flag.result.yards < 2000,
       "EK path yards are a real walk (" .. tostring(flag.result and flag.result.yards) .. ")")
end

do
    local flag = { done = false }
    Adapter.EstimateTravelSeconds(
        { continent = 0, x = -9459, y = 43 },
        { continent = 0, x = -8840.56, y = 489.7 },
        {},
        function(seconds, reason)
            flag.done = true
            flag.seconds, flag.reason = seconds, reason
        end)
    waitFor(flag)
    ok(flag.done and type(flag.seconds) == "number" and flag.seconds > 50 and flag.seconds < 600,
       "EK travel time is a positive number of seconds (" .. tostring(flag.seconds) .. ")")
end

-- Kalimdor: Auberdine to Astranaar.
do
    local flag = { done = false }
    Adapter.RequestPath(
        { continent = 1, x = 6341.38, y = 557.68 },
        { continent = 1, x = 2827.34, y = -289.24 },
        {},
        function(result, reason)
            flag.done = true
            flag.result, flag.reason = result, reason
        end)
    waitFor(flag)
    ok(flag.done and flag.result and flag.result.points and #flag.result.points > 2,
       "Kalimdor path returns geometry")
    ok(flag.result and flag.result.yards and flag.result.yards > 1000,
       "Kalimdor path yards are a real walk (" .. tostring(flag.result and flag.result.yards) .. ")")
end

do
    local flag = { done = false }
    Adapter.EstimateTravelSeconds(
        { continent = 1, x = 6341.38, y = 557.68 },
        { continent = 1, x = 2827.34, y = -289.24 },
        {},
        function(seconds, reason)
            flag.done = true
            flag.seconds, flag.reason = seconds, reason
        end)
    waitFor(flag)
    ok(flag.done and type(flag.seconds) == "number" and flag.seconds > 50,
       "Kalimdor travel time is a positive number of seconds (" .. tostring(flag.seconds) .. ")")
end

do
    local flag = { done = false }
    Adapter.BatchWalkCosts(
        { continent = 0, x = -9459, y = 43 },
        {
            { continent = 0, x = -8840.56, y = 489.7 },
            { continent = 0, x = -8914, y = -135 },
        },
        {},
        function(costs, reason)
            flag.done = true
            flag.costs, flag.reason = costs, reason
        end)
    waitFor(flag)
    ok(flag.done and flag.costs and type(flag.costs[1]) == "number" and type(flag.costs[2]) == "number",
       "batch walk costs return yards for both EK targets")
end

-- Combat lockdown: no Lua error, pending/combat fallback.
combatOn = true
do
    local flag = { done = false }
    local okCall, err = pcall(function()
        Adapter.RequestPath(
            { continent = 0, x = -9459, y = 43 },
            { continent = 0, x = -8840.56, y = 489.7 },
            {},
            function(result, reason)
                flag.done = true
                flag.result, flag.reason = result, reason
            end)
    end)
    drain()
    ok(okCall, "combat RequestPath does not raise (" .. tostring(err) .. ")")
    ok(flag.done and flag.result == nil and flag.reason == "combat",
       "combat RequestPath reports combat fallback")
end

combatOn = false
do
    local pass, lines = Adapter.SelfTest()
    ok(pass, "hidden self-test routes pass")
    ok(lines and #lines >= 2, "hidden self-test prints a line per route")
end

ok(ShortestPathForever.API.marker == "keep", "mocked API still unchanged after searches")

io.write(string.format("%d passed, %d failed\n", passed, failed))
if failed > 0 then
    os.exit(1)
end
