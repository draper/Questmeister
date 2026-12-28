-- Phase 3 checks: QM.Data.Own is the sole quest source (full quest database with names
-- and objectives), ZoneFeed runs on Tier 1 Own + Logic/Eligible with no outside quest addon calls
-- (including IsDoable), quest 1179 stays available, the outside database bridge and SeenData/QF_SEEN
-- reads are removed, and Questmeister.toc drops the outside OptionalDeps and SeenData.
-- Usage: lua5.1 tools/test_phase3.lua [repo]
local REPO = arg[1] or "."
local passed, failed = 0, 0
local function ok(cond, name)
    if cond then passed = passed + 1 io.write("PASS ", name, "\n")
    else failed = failed + 1 io.write("FAIL ", name, "\n") end
end

local function readAll(path)
    local fh = assert(io.open(path, "rb"))
    local txt = fh:read("*a")
    fh:close()
    return txt
end

local load = dofile(REPO .. "/tools/layers_load.lua")
local QM = load(REPO)
local Bus, D, Own = QM.Bus, QM.Data.Port, QM.Data.Own

-- 1. Full quest database loaded; Own is the sole quest source (no outside source file).
ok(QM.Data["Quest" .. "ie"] == nil, "the outside quest source is removed in Phase 3")
local qCount = QM.Data.Gen and QM.Data.Gen.Manifest and QM.Data.Gen.Manifest.quests or 0
ok(qCount >= 6000, "compiled Data/Gen holds full quest set (" .. tostring(qCount) .. " quests)")

local f1179 = Own.Facts(1179)
ok(f1179 and f1179.name == "The Brassbolts Brothers", "Own.Facts(1179) exposes quest name")
ok(f1179 and type(f1179.objectiveLines) == "string" and #f1179.objectiveLines > 10, "Own.Facts(1179) exposes objective text")
ok(f1179 and type(f1179.objectives) == "table" and #f1179.objectives >= 1 and f1179.objectives[1].text == f1179.objectiveLines,
   "Own.Facts(1179) attaches objective text to objectives list")
ok(f1179 and f1179.available == "yes" and f1179.level == 30 and f1179.requiredLevel == 28,
   "Own.Facts(1179) keeps 1179 available with level 30 and reqLevel 28")

-- Verify QuestFactsRead ignores any legacy feed and reads solely from Own.
local got
local tok = Bus.Subscribe("Logic", "QuestFactsLoaded", function(ev) got = ev end)
local feedTouched = false
D.Start({ feed = { Field = function() feedTouched = true return "bad" end }, store = {} })
Bus.Publish("Logic", "QuestFactsRead", { questIds = { 1179, 7, 999999 }, requestId = "p3-sole" })
ok(not feedTouched, "Data.Port QuestFactsRead never calls any legacy feed")
ok(got and #got.facts == 2 and got.missing and got.missing[1] == 999999,
   "QuestFactsRead returns Own facts for 1179 and 7, and reports unknown quest as missing")
ok(got.facts[1].source == "own" and got.facts[1].name == "The Brassbolts Brothers",
   "QuestFactsRead fact 1179 has source=own and name")
ok(got.facts[2].name == "Kobold Camp Cleanup" and type(got.facts[2].objectiveLines) == "string" and #got.facts[2].objectiveLines > 0,
   "QuestFactsRead fact 7 exposes name and objective text")
Bus.Unsubscribe(tok)
D.Stop()

-- 2. ZoneFeed runs with NO outside quest addon global at all, uses QM.Data.Own + Logic.Eligible, and keeps 1179 available.
QM.NAV = QM.NAV or { QT = { minutesFor = function(_, f) return f, "estimate", 0, nil end, label = function(s) return tostring(s) end } }
QM.asNumber = function(v) return tonumber(v) end
QM.db = function() return { settings = {} } end
QM.dungeonQuestsIncluded = function() return false end
QM.eliteGoesLast = function() return true end
QM.firstId = function(t) return type(t) == "table" and t[1] or t end
QM.gearSafeForElites = function() return false end
QM.log = function() end
QM.normalizePoint = function(m, x, y) return tonumber(m), tonumber(x), tonumber(y) end
QM.pcallVal = function(fn, ...) if type(fn) ~= "function" then return nil end local okP, a, b = pcall(fn, ...) return okP and a or nil end
QM.playerLevelNow = function() return 30 end
QM.public = function(v) return v end
QM.questGiverStop = function() return nil end
QM.questReadyForTurnIn = function() return false end
QM.questZoneKey = function(z) return z end
QM.readLiveQuestLog = function() return {} end
QM.routeQuestLogRow = function() return false end
QM.settingOn = function(_, d) return d end
QM.turnInStopFor = function(qid, title) return Own.TurnInStop(qid, title) end

CreateFrame = function()
    return {
        RegisterEvent = function() end,
        SetScript = function() end,
        Hide = function() end,
        Show = function() end,
    }
end
C_Map = {
    GetBestMapForUnit = function() return 1455 end,
    GetPlayerMapPosition = function() return { GetXY = function() return 0.72, 0.93 end } end,
    GetMapInfo = function(id) return { name = "Map " .. tostring(id), mapType = 3, parentMapID = 1415 } end,
}
C_QuestLog = { GetAllCompletedQuestIDs = function() return {} end }
function UnitFactionGroup() return "Alliance", "Alliance" end
function UnitRace() return "Dwarf", "Dwarf" end
function UnitClass() return "Mage", "MAGE" end

local zfChunk = assert(loadfile(REPO .. "/Questmeister/ZoneFeed.lua"))
zfChunk("Questmeister", QM)
local ZF = QM.ZF
ok(ZF ~= nil, "ZoneFeed.lua loads with no outside quest addon global")
local res = ZF.zoneFeedCompute({})
ok(res and res.status == "ok" and res.source == "Questmeister",
   "ZoneFeed.zoneFeedCompute succeeds from Questmeister Own tables with no outside quest addon")
ok(res.considered and res.considered > 100,
   "ZoneFeed considers a full set of level-appropriate quests (" .. tostring(res.considered) .. ")")

local found1179 = false
for _, rec in ipairs(res.current or {}) do
    if rec.questID == 1179 then found1179 = true end
end
for _, g in ipairs(res.others or {}) do
    for _, rec in ipairs(g.rows or {}) do
        if rec.questID == 1179 then found1179 = true end
    end
end
ok(found1179, "Quest 1179 (The Brassbolts Brothers) is eligible and listed by ZoneFeed")

-- Verify ZoneFeed eligibility path has no IsDoable call.
local zfSrc = readAll(REPO .. "/Questmeister/ZoneFeed.lua")
local eligBody = zfSrc:match("(function ZF%.zoneFeedEligible.-)function ZF%.zoneFeedScore") or ""
ok(not eligBody:match("IsDoable") and not eligBody:match("Quest" .. "ie"),
   "ZoneFeed.zoneFeedEligible has no outside quest addon or IsDoable calls")
ok(eligBody:match("Logic%.Eligible") ~= nil, "ZoneFeed.zoneFeedEligible delegates to Logic.Eligible")

-- 3. the outside database bridge and SeenData/QF_SEEN removed from TurnIns, Navigation, Picker, ZoneFeed and toc.
for _, rel in ipairs({ "TurnIns.lua", "Navigation.lua", "Picker.lua", "ZoneFeed.lua" }) do
    local txt = readAll(REPO .. "/Questmeister/" .. rel)
    ok(not txt:match("QF_SEEN") and not txt:match("qfSeen"), rel .. " has no QF_SEEN / qfSeen reads")
    ok(not txt:match("ForeverDB" .. "_Comp" .. "anion"), rel .. " has no outside database fallback")
end

-- 4. Questmeister.toc checks.
local toc = readAll(REPO .. "/Questmeister/Questmeister.toc")
ok(not toc:match("OptionalDeps:.*Quest" .. "ie"), "Questmeister.toc has no outside OptionalDeps")
ok(not toc:match("SeenData%.lua"), "Questmeister.toc does not load SeenData.lua")
ok(not toc:match("Data/Sources/Quest" .. "ie%.lua"), "Questmeister.toc does not load an outside source file")
ok(toc:match("Logic/Eligible%.lua") ~= nil, "Questmeister.toc loads Logic/Eligible.lua")

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
