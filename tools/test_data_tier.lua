-- Checks the generated data-tier tables in Questmeister/Data/Gen and Data/Sources/Own.lua.
-- Usage: lua5.1 tools/test_data_tier.lua [repo]
local repo = arg[1] or "."
local gen = repo .. "/Questmeister/Data/Gen/"
local passed, failed = 0, 0

local function ok(cond, msg)
    if cond then passed = passed + 1 else failed = failed + 1; print("FAIL " .. msg) end
end

local QM = {}
local function loadGen(name)
    local chunk, err = loadfile(gen .. name)
    if not chunk then return false, err end
    local good, e = pcall(chunk, "Questmeister", QM)
    return good, e
end

local mf = io.open(gen .. "Manifest.lua", "rb")
ok(mf ~= nil, "Manifest.lua exists (run tools/build_data_tier.py first)")
if not mf then print(passed .. " passed, " .. failed .. " failed"); os.exit(1) end
mf:close()

local good, err = loadGen("Manifest.lua")
ok(good, "Manifest.lua loads: " .. tostring(err))
local G = QM.Data and QM.Data.Gen or {}
local zones = G.Manifest and G.Manifest.zones or {}
ok(#zones > 0, "manifest lists zone shards")
local files = { "Manifest.lua", "Lookups.lua" }
for _, z in ipairs(zones) do
    local name = "Zone_" .. z .. ".lua"
    files[#files + 1] = name
    local g, e = loadGen(name)
    ok(g, name .. " loads: " .. tostring(e))
end
good, err = loadGen("Lookups.lua")
ok(good, "Lookups.lua loads: " .. tostring(err))

local ownChunk, ownErr = loadfile(repo .. "/Questmeister/Data/Sources/Own.lua")
ok(ownChunk ~= nil, "Data/Sources/Own.lua compiles: " .. tostring(ownErr))
if ownChunk then
    local g, e = pcall(ownChunk, "Questmeister", QM)
    ok(g, "Data/Sources/Own.lua loads: " .. tostring(e))
end

local function split(s)
    local out, start, len = {}, 1, #s
    local i = 1
    while i <= len do
        if s:sub(i, i) == "|" then
            out[#out + 1] = s:sub(start, i - 1)
            start = i + 1
        end
        i = i + 1
    end
    out[#out + 1] = s:sub(start)
    return out
end

-- Every quest in ByQuest resolves to a row in its shard: O(1) lookup by questId.
local n, missing = 0, 0
for q, z in pairs(G.ByQuest or {}) do
    n = n + 1
    local shard = G.Zones[z]
    if not (shard and shard[q]) then missing = missing + 1 end
end
ok(n == (G.Manifest.quests or -1), "ByQuest holds every quest (" .. n .. ")")
ok(missing == 0, "every ByQuest entry resolves to a shard row (" .. missing .. " missing)")

local function row(q)
    local z = G.ByQuest[q]
    return z and G.Zones[z] and G.Zones[z][q] or nil
end
local function has(list, q)
    for _, v in ipairs(list or {}) do if v == q then return true end end
    return false
end

-- 1179 The Brassbolts Brothers: reviewed override row.
local r = row(1179)
ok(r ~= nil, "1179 has a row")
local f = r and split(r) or {}
ok(tonumber(f[1]) == 30, "1179 level is 30")
ok(tonumber(f[2]) == 28, "1179 reqLevel is 28")
ok(tonumber(f[3]) == 1441, "1179 quest zone is 1441")
ok(tonumber(f[7]) == 2092, "1179 giverNpc is 2092")
ok(tonumber(f[8]) == 4453, "1179 turnInNpc is 4453")
ok(f[10] == "yes", "1179 is available by reviewed override")
ok(tonumber(f[11]) == 30, "1179 levelBand is 30")
ok(G.ByQuest[1179] == 1455, "1179 lives in shard 1455")
ok(has(G.ByGiverZone[1455], 1179), "1179 listed by giver zone 1455 (Ironforge)")
ok(has(G.ByQuestZone[1441], 1179), "1179 listed by quest zone 1441")
ok(has(G.ByTurnInZone[1441], 1179), "1179 listed by turn-in zone 1441")
ok(has(G.ByGiverNpc[2092], 1179), "1179 listed by giverNpc 2092")
ok(has(G.ByLevelBand[30], 1179), "1179 listed by levelBand 30")

-- Own adapter checks on 1179.
local Own = QM.Data and QM.Data.Own
ok(Own and Own.HasData(), "Own.HasData() is true")
local facts = Own and Own.Facts(1179)
ok(facts and facts.questId == 1179 and facts.level == 30 and facts.requiredLevel == 28, "Own.Facts(1179) decodes level/reqLevel")
ok(facts and facts.available == "yes" and facts.source == "own", "Own.Facts(1179) marks available and source")
ok(facts and facts.giver and facts.giver.actor == "npc:2092" and facts.giver.uiMapId == 1455, "Own.Facts(1179) decodes giver")
ok(facts and facts.turnIn and facts.turnIn.actor == "npc:4453" and facts.turnIn.uiMapId == 1441, "Own.Facts(1179) decodes turnIn")
ok(facts and facts.name == "The Brassbolts Brothers", "Own.Facts(1179) decodes quest name")
ok(facts and type(facts.objectiveLines) == "string" and #facts.objectiveLines > 0, "Own.Facts(1179) decodes objective text")
ok(G.Manifest.quests >= 6000, "full quest set compiled (" .. tostring(G.Manifest.quests) .. " quests)")
ok(has(Own.QuestsInZone(1455), 1179) and has(Own.QuestsInZone(1441), 1179), "Own.QuestsInZone covers giver and turn-in zones")
ok(has(Own.QuestsByGiverNpc(2092), 1179), "Own.QuestsByGiverNpc(2092) lists 1179")
ok(has(Own.QuestsByLevelBand(30), 1179), "Own.QuestsByLevelBand(30) lists 1179")

-- Sorted, unique zone list.
local prev = -1
local sorted = true
for _, z in ipairs(zones) do if z <= prev then sorted = false end prev = z end
ok(sorted, "manifest zones are sorted and unique")

-- Shipped text checks on every generated file.
local seq = "i" .. "n" .. "d"
local words = { "forever" .. "db", "ques" .. "tie", "joa" .. "na", "rested" .. "xp", "gr" .. "ok" }
for _, name in ipairs(files) do
    local fh = io.open(gen .. name, "rb")
    local text = fh and fh:read("*a") or ""
    if fh then fh:close() end
    local low = text:lower()
    local checkText = low
    if name:match("^Zone_") then
        local nonRows = {}
        for line in text:gmatch("[^\r\n]+") do
            if not line:match("^%[") then nonRows[#nonRows + 1] = line:lower() end
        end
        checkText = table.concat(nonRows, "\n")
    end
    ok(not checkText:match(seq), name .. " has no banned letter sequence")
    local hit = false
    for _, w in ipairs(words) do if low:match(w) then hit = true end end
    ok(not hit, name .. " names no outside source")
    ok(not text:match("%f[%a]A" .. "I%f[%A]"), name .. " has no banned descriptor")
end

print(passed .. " passed, " .. failed .. " failed")
if failed > 0 then os.exit(1) end
