-- Faction resolution: Alliance known, unknown then Alliance, and a faction change, with 0 Horde picks.
-- Usage: lua5.1 tools/test_faction_resolution.lua <repo>

dofile((arg[1] or ".") .. "/tools/qm_harness.lua")

-- Faction resolution for an Alliance character: Horde picks must stay at 0.
local NL = string.char(10)
REGION[1443] = { 1, -2545.83, -262.50, 452.08, 4233.33 }
pos.map = 1443; pos.mx = 0.34; pos.my = 0.20; pos.inst = 1
zoneName = "Desolace"
GetRealmName = function() return "" end

local faction, race = "Alliance", "Dwarf"
UnitFactionGroup = function() return faction, faction end
UnitRace = function() return race, race end

local function hordeInFeed()
    local ZF = qm.ZF
    local Own = qm.Data.Own
    local okc, res = pcall(ZF.zoneFeedCompute)
    local n, horde = 0, 0
    local seen = {}
    local function visit(rec, depth)
        if type(rec) ~= "table" or depth > 4 or seen[rec] then return end
        seen[rec] = true
        local qid = rec.questID or rec.id or rec.qid
        if qid and type(qid) == "number" then
            n = n + 1
            local f = Own.Facts(qid)
            if f and f.faction == "H" then horde = horde + 1 end
        end
        for _, w in pairs(rec) do
            if type(w) == "table" then visit(w, depth + 1) end
        end
    end
    if type(res) == "table" then visit(res, 0) end
    return okc, n, horde
end

local function hordeGuideStops()
    local GM = qm.GuideMe
    local Own = qm.Data.Own
    local horde = 0
    if GM and type(GM.orderedStops) == "function" then
        local oks, stops = pcall(GM.orderedStops)
        if oks and type(stops) == "table" then
            for _, s in ipairs(stops) do
                local f = s.questID and Own.Facts(s.questID)
                if f and f.faction == "H" then horde = horde + 1 end
            end
        end
    end
    return horde
end

local function checkAlliance(label)
    local okc, n, horde = hordeInFeed()
    local side = qm.ZF.zoneFeedPlayerIdentity()
    ok(okc and side == "A", label .. ": faction resolves to Alliance (got " .. tostring(side) .. ")")
    ok(n > 0, label .. ": the feed lists quests (" .. n .. ")")
    ok(horde == 0, label .. ": 0 Horde quests in the feed (got " .. horde .. " of " .. n .. ")")
    ok(hordeGuideStops() == 0, label .. ": 0 Horde Guide me stops (got " .. hordeGuideStops() .. ")")
    local ziz = qm.Data.Own.Facts(1483)
    local E = qm.Logic and qm.Logic.Eligible
    ok(E ~= nil and type(E.Check) == "function" and ziz ~= nil, label .. ": the eligibility check is available")
    if E and type(E.Check) == "function" and ziz then
        local allowed = E.Check({ id = 1483, faction = ziz.faction, races = ziz.races, classes = ziz.classes }, { level = 30, faction = side, race = race, class = "SHAMAN" }, { inLog = false })
        ok(allowed == false, label .. ": Horde quest 1483 is not eligible")
    else
        ok(false, label .. ": Horde quest 1483 is not eligible")
    end
end

-- 1. Alliance with the faction known from login.
faction, race = "Alliance", "Dwarf"
login(nil)
advance(1, 20)
checkAlliance("known Alliance")

-- 2. Faction unknown at login, then Alliance arrives.
faction, race = nil, nil
login(nil)
advance(1, 20)
local _, nU, hordeU = hordeInFeed()
ok(nU > 0, "unknown faction: the feed lists quests (" .. tostring(nU) .. ")")
ok(hordeU == 0, "unknown faction: 0 Horde quests in the feed (got " .. tostring(hordeU) .. " of " .. tostring(nU) .. ")")
local zizU = qm.Data.Own.Facts(1483)
local EU = qm.Logic and qm.Logic.Eligible
ok(EU ~= nil and type(EU.Check) == "function" and zizU ~= nil, "unknown faction: the eligibility check is available")
if EU and type(EU.Check) == "function" and zizU then
    ok(EU.Check({ id = 1483, faction = zizU.faction, races = zizU.races, classes = zizU.classes }, { level = 30, faction = qm.ZF.zoneFeedPlayerIdentity(), race = nil, class = "SHAMAN" }, { inLog = false }) == false, "unknown faction: Horde quest 1483 is not eligible")
else
    ok(false, "unknown faction: Horde quest 1483 is not eligible")
end
faction, race = "Alliance", "Dwarf"
fire("PLAYER_ENTERING_WORLD", false, false)
fire("QUEST_LOG_UPDATE")
advance(1, 20)
checkAlliance("unknown then Alliance")

-- 3. Faction change: Horde character, then Alliance in the same session.
faction, race = "Horde", "Scourge"
login(nil)
advance(1, 20)
local _, _, hordeH = hordeInFeed()
ok(qm.ZF.zoneFeedPlayerIdentity() == "H", "faction change: starts as Horde")
faction, race = "Alliance", "Dwarf"
-- Only game events: the addon must notice the faction change by itself.
fire("PLAYER_ENTERING_WORLD", false, false)
fire("QUEST_LOG_UPDATE")
fire("ZONE_CHANGED_NEW_AREA")
advance(1, 20)
checkAlliance("Horde then Alliance")

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
io.write("OK faction-resolution\n")
