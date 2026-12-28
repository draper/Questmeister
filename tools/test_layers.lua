-- Layer lint for the three-layer files under plain Lua 5.1.
-- Core/Bus.lua, Core/Events.lua, the pure Data/ files and every Logic/ file must not name a game
-- global, read the clock or files, or reach another layer except through the bus. The two game
-- edges (Data/Game.lua, Core/Boot.lua) may call the client but never use OnUpdate. The toc loads
-- the Core and Data files after the legacy files, then only the optimizer's Logic files, Boot,
-- then TwinmapBridge.lua last.
-- Usage: lua5.1 tools/test_layers.lua <repo>

local REPO = arg[1] or "."
local passed, failed = 0, 0

local function ok(cond, name)
    if cond then passed = passed + 1 io.write("PASS ", name, "\n")
    else failed = failed + 1 io.write("FAIL ", name, "\n") end
end

local function readAll(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local s = f:read("*a")
    f:close()
    return s
end

-- Source with comments and string literals blanked, so only code is checked.
local function codeOnly(src)
    local out, i, n = {}, 1, #src
    while i <= n do
        local c, two = src:sub(i, i), src:sub(i, i + 1)
        if two == "--" then
            local level = src:match("^%-%-%[(=*)%[", i)
            local close = level and src:find("]" .. level .. "]", i, true)
            local stop = close and (close + #level + 1) or (src:find("\n", i, true) or n + 1) - 1
            i = stop + 1
            out[#out + 1] = " "
        elseif c == '"' or c == "'" then
            local j = i + 1
            while j <= n and src:sub(j, j) ~= c do
                if src:sub(j, j) == "\\" then j = j + 1 end
                j = j + 1
            end
            i = j + 1
            out[#out + 1] = '""'
        elseif src:match("^%[=*%[", i) then
            local level = src:match("^%[(=*)%[", i)
            local close = src:find("]" .. level .. "]", i, true)
            i = (close or n) + #level + 2
            out[#out + 1] = '""'
        else
            out[#out + 1] = c
            i = i + 1
        end
    end
    return table.concat(out)
end

-- Game globals and other names these files may not use (a word not after "." or ":").
local BANNED = {
    "CreateFrame", "GetTime", "UnitPosition", "GetPlayerMapPosition", "QUESTMEISTER_DB", "SlashCmdList",
    "UIParent", "WorldMapFrame", "Minimap", "DEFAULT_CHAT_FRAME", "GetLibOutsideDB", "LibOutsideDB",
    "OutsideLoader", "Outside", "OutsideDB", "hooksecurefunc", "issecretvalue", "UnitOnTaxi", "TaxiNodeName",
    "GetFactionInfo", "UnitLevel", "UnitRace", "UnitClass", "UnitFactionGroup", "UnitXP", "UnitXPMax",
    "GetQuestLogTitle", "GetNumQuestLogEntries", "SelectQuestLogEntry", "GetQuestTagInfo",
    "IsQuestFlaggedCompleted", "GetAllCompletedQuestIDs", "GetZoneText", "GetRealZoneText", "InCombatLockdown",
    "time", "date", "print", "os", "io", "_G", "getfenv", "setfenv", "loadstring", "dofile", "require",
}
local BANNED_SET = {}
for _, name in ipairs(BANNED) do BANNED_SET[name] = true end

-- Problems in one file's code: game globals, C_ tables, OnUpdate, and QM tables of other layers.
local function problems(code, allowedQM)
    local found = {}
    local padded = "\n" .. code
    for before, word in padded:gmatch("([^%w_%.:])([%a_][%w_]*)") do
        if BANNED_SET[word] or word:match("^C_%u") then found[#found + 1] = word end
    end
    if code:match("OnUpdate") then found[#found + 1] = "OnUpdate" end
    for name in code:gmatch("QM%.([%a_][%w_]*)") do
        if not allowedQM[name] then found[#found + 1] = "QM." .. name end
    end
    return found
end

-- The lint checks itself first.
do
    local sample = codeOnly('local f = CreateFrame("Frame") -- GetTime()\nlocal s = "UIParent" .. x.time\nC_Map.GetBestMapForUnit("player")\nQM.UI.Lanes = 1')
    local found = table.concat(problems(sample, { Logic = true }), " ")
    ok(found == "CreateFrame C_Map QM.UI", "lint catches globals in code only, not in strings, comments or fields (" .. found .. ")")
end

-- Which QM tables each folder may name: its own, plus Entities and the bus for Logic.
local ALLOWED = {
    Core = { Bus = true, Events = true },
    Data = { Entities = true, Bus = true, Data = true },
    Logic = { Logic = true, Entities = true, Bus = true },
}
local _, FILES = dofile(REPO .. "/tools/layers_load.lua")
local function readLayer(file)
    return readAll(REPO .. "/Questmeister/" .. file) or readAll(REPO .. "/tools/layers/" .. file)
end
local LAYER_FILES, LOGIC = {}, {}
for _, file in ipairs(FILES) do
    LAYER_FILES[#LAYER_FILES + 1] = { file, ALLOWED[file:match("^(%a+)/")] }
    local name = file:match("^Logic/(.+)%.lua$")
    if name then LOGIC[#LOGIC + 1] = name end
end

for _, entry in ipairs(LAYER_FILES) do
    local file, allowed = entry[1], entry[2]
    local src = readLayer(file)
    if not src then
        ok(false, file .. " exists")
    else
        local found = problems(codeOnly(src), allowed)
        ok(#found == 0, file .. ": no game globals or other layers" .. (#found > 0 and (" (" .. table.concat(found, ", ") .. ")") or ""))
    end
end

-- Logic reaches the Data layer only through the bus: no Data/ file other than Entities is named.
do
    local bad = {}
    for _, name in ipairs(LOGIC) do
        local code = codeOnly(readLayer("Logic/" .. name .. ".lua") or "")
        if code:match("QM%.Data") or code:match("QM%.UI") or code:match("QM%.NAV") then bad[#bad + 1] = name end
    end
    ok(#bad == 0, "Logic names no Data, UI or NAV table" .. (#bad > 0 and (": " .. table.concat(bad, ", ")) or ""))
end

-- The game edges: client calls allowed, OnUpdate never, and only the QM tables they need.
local EDGES = {
    { "Data/Game.lua", { Data = true, Bus = true, Entities = true, public = true, db = true, characterKey = true,
                         readLiveQuestLog = true, OutsideFeedAdapter = true, NAV = true, ZF = true } },
    { "Core/Boot.lua", { Bus = true, Data = true, Logic = true, TravelTime = true } },
}
for _, entry in ipairs(EDGES) do
    local code = codeOnly(readAll(REPO .. "/Questmeister/" .. entry[1]) or "")
    ok(code ~= "", entry[1] .. " exists")
    ok(not code:match("OnUpdate"), entry[1] .. ": no OnUpdate")
    local bad = {}
    for name in code:gmatch("QM%.([%a_][%w_]*)") do
        if not entry[2][name] then bad[#bad + 1] = "QM." .. name end
    end
    ok(#bad == 0, entry[1] .. ": names only its own QM tables" .. (#bad > 0 and (" (" .. table.concat(bad, ", ") .. ")") or ""))
end
do
    local code = codeOnly(readAll(REPO .. "/Questmeister/Data/Game.lua") or "")
    ok(not code:match("C_Timer"), "Data/Game.lua takes timers from the bus scheduler, not C_Timer")
end

-- Restricted events: the client blocks an addon that registers the combat log (a popup at every
-- login), so no loaded file may name it except Data/Game.lua's list of events it never registers.
do
    local toc = readAll(REPO .. "/Questmeister/Questmeister.toc") or ""
    local named = {}
    for line in toc:gmatch("[^\r\n]+") do
        local file = line:match("^%s*([^#%s][^\r\n]-%.lua)%s*$")
        if file then
            -- Raw lines, strings kept (a RegisterEvent takes the name as a string); comments skipped.
            local src = readAll(REPO .. "/Questmeister/" .. file:gsub("\\", "/")) or ""
            local n = 0
            local hit = src:find("COMBAT_LOG_EVENT", 1, true) or src:find("CombatLogGetCurrentEventInfo", 1, true)
            for codeLine in (hit and (src .. "\n") or ""):gmatch("([^\n]*)\n") do
                n = n + 1
                codeLine = codeLine:gsub("%-%-.*$", "")
                if (codeLine:match("COMBAT_LOG_EVENT") or codeLine:match("CombatLogGetCurrentEventInfo"))
                   and not (file == "Data/Game.lua" and codeLine:match("^G%.RESTRICTED%s*=")) then
                    named[#named + 1] = file .. ":" .. n
                end
            end
        end
    end
    ok(#named == 0, "no loaded file registers or reads the combat log" .. (#named > 0 and (": " .. table.concat(named, ", ")) or ""))
end

-- The toc: Core and Data files after the legacy files, then only the optimizer's Logic files, Boot
-- last.
local OPTIMIZER_LOGIC = {
    ["Logic/Ask.lua"] = true, ["Logic/Settings.lua"] = true, ["Logic/Eligible.lua"] = true, ["Logic/Rules.lua"] = true, ["Logic/Learn.lua"] = true,
    ["Logic/Estimate.lua"] = true, ["Logic/Bundles.lua"] = true, ["Logic/Stall.lua"] = true,
    ["Logic/Explain.lua"] = true, ["Logic/Optimizer.lua"] = true,
}
do
    local toc = readAll(REPO .. "/Questmeister/Questmeister.toc") or ""
    local lines, logic, firstLayer, lastLegacy = {}, 0, nil, 0
    local lastData, firstLogic = 0, nil
    for line in toc:gmatch("[^\r\n]+") do
        if not line:match("^#") and line:match("%S") then
            lines[#lines + 1] = line
            if line:match("^%s*Logic[/\\]") then
                if not OPTIMIZER_LOGIC[line:match("^%s*(.-)%s*$")] then logic = logic + 1 end
                firstLogic = firstLogic or #lines
            end
            if line:match("^%s*Data[/\\]") then lastData = #lines end
            if line:match("^%s*Core[/\\]") or line:match("^%s*Data[/\\]") or line:match("^%s*Logic[/\\]") then
                firstLayer = firstLayer or #lines
            elseif line ~= "TwinmapBridge.lua" and line ~= "GuideMe.lua" then
                lastLegacy = #lines
            end
        end
    end
    ok(logic == 0, "Questmeister.toc loads no Logic file but the optimizer's")
    ok(firstLogic == nil or firstLogic > lastData, "the optimizer's Logic files load after the Data files")
    ok(firstLayer ~= nil and firstLayer > lastLegacy, "Core and Data files load after every legacy file")
    ok(lines[#lines] == "TwinmapBridge.lua", "TwinmapBridge.lua loads last")
    ok(lines[#lines - 1] == "GuideMe.lua", "GuideMe.lua loads just before TwinmapBridge.lua")
    ok(lines[#lines - 2] == "Core/Boot.lua", "Core/Boot.lua loads just before GuideMe.lua")
    local listed = {}
    for _, l in ipairs(lines) do listed[l] = true end
    local missing = {}
    for _, file in ipairs(FILES) do
        if (not file:match("^Logic/") or OPTIMIZER_LOGIC[file]) and not listed[file] then missing[#missing + 1] = file end
    end
    ok(#missing == 0, "every Core, Data and optimizer Logic file is in the toc" .. (#missing > 0 and (": " .. table.concat(missing, ", ")) or ""))
    ok(listed["Data/Game.lua"] == true, "Data/Game.lua is in the toc")
end

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
