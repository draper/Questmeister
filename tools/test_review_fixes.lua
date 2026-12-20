-- Review fixes: eligibility fields in compiled rows, quest 1179 rejected for Horde,
-- one gray cutoff, candidates filtered before the nearest-N cutoff, no stray backslashes.
-- Usage: lua5.1 tools/test_review_fixes.lua [repo]
local REPO = arg[1] or "."
local passed, failed = 0, 0
local function ok(cond, name)
    if cond then passed = passed + 1 io.write("PASS ", name, "\n")
    else failed = failed + 1 io.write("FAIL ", name, "\n") end
end

local load = dofile(REPO .. "/tools/layers_load.lua")
local QM = load(REPO)
local Own = QM.Data.Own

local f = Own.Facts(1179)
ok(f and f.faction == "A", "1179 is compiled as Alliance-only (" .. tostring(f and f.faction) .. ")")
ok(f and type(f.races) == "table" and #f.races == 4, "1179 lists its four Alliance races")

local E = QM.Logic.Eligible
local horde = { level = 30, faction = "H", race = "Orc", class = "WARRIOR", completed = {} }
local alliance = { level = 30, faction = "A", race = "Dwarf", class = "WARRIOR", completed = {} }
local okH, whyH = E.Check({ id = 1179, minLevel = f.requiredLevel, faction = f.faction, races = f.races, classes = f.classes }, horde, {})
ok(okH == false and whyH == "faction", "1179 is rejected for a Horde Orc Warrior at level 30 (" .. tostring(whyH) .. ")")
local okA = E.Check({ id = 1179, minLevel = f.requiredLevel, faction = f.faction, races = f.races, classes = f.classes }, alliance, {})
ok(okA == true, "1179 stays eligible for an Alliance Dwarf Warrior at level 30")

local counts = { faction = 0, races = 0, classes = 0, prereq = 0, exclusive = 0, tag = 0 }
local stray, named, objText, total = 0, 0, 0, 0
for q in pairs(QM.Data.Gen.ByQuest) do
    local x = Own.Facts(q)
    total = total + 1
    if x.faction then counts.faction = counts.faction + 1 end
    if x.races then counts.races = counts.races + 1 end
    if x.classes then counts.classes = counts.classes + 1 end
    if x.prereqsAll or x.prereqsAny then counts.prereq = counts.prereq + 1 end
    if x.exclusive then counts.exclusive = counts.exclusive + 1 end
    if x.tag then counts.tag = counts.tag + 1 end
    if x.name then named = named + 1 end
    if x.objectiveLines then objText = objText + 1 end
    for _, t in ipairs({ x.name or "", x.objectiveLines or "" }) do
        if t:find("\\", 1, true) then stray = stray + 1 end
    end
end
ok(stray == 0, "decoded names and objective text contain no stray backslashes (" .. stray .. ")")
ok(Own.Facts(176).name == 'WANTED: "Hogger"', "176 decodes as WANTED: \"Hogger\" (" .. tostring(Own.Facts(176).name) .. ")")
ok(Own.Facts(610).name == '"Pretty Boy" Duncan', "610 decodes as \"Pretty Boy\" Duncan")
for _, k in ipairs({ "faction", "races", "classes", "prereq", "exclusive", "tag" }) do
    ok(counts[k] > 0, "compiled rows carry " .. k .. " (" .. counts[k] .. " rows)")
end
io.write(string.format("coverage: %d rows, %d named, %d with objective text, %d without\n", total, named, objText, total - objText))

-- Gray cutoff: ZoneFeed uses Logic/Rules.lua grayCutoff.
QM.public = function(v) return v end
QM.pcallVal = function(fn, ...) if type(fn) ~= "function" then return nil end local o, a, b = pcall(fn, ...) if o then return a, b end end
QM.asNumber = function(v) return tonumber(v) end
QM.playerLevelNow = function() return 30 end
QM.db = function() return { settings = {} } end
CreateFrame = function() return { RegisterEvent = function() end, SetScript = function() end, Hide = function() end, Show = function() end } end
local zfChunk = assert(loadfile(REPO .. "/Questmeister/ZoneFeed.lua"))
zfChunk("Questmeister", QM)
local ZF = QM.ZF
local cut = QM.Logic.Rules.defaults.grayCutoff
ok(ZF.zoneFeedGrayLevel(30) == 30 - cut, "ZoneFeed gray level at 30 matches Rules grayCutoff " .. cut .. " (" .. tostring(ZF.zoneFeedGrayLevel(30)) .. ")")
local okr, rule = QM.Logic.Rules.Check({ questId = 1, level = 30 - cut }, { level = 30, completed = {}, inLog = {} }, QM.Logic.Rules.defaults)
ok(okr == true, "Rules keeps a quest exactly grayCutoff levels below")
local okr2, rule2 = QM.Logic.Rules.Check({ questId = 1, level = 30 - cut - 1 }, { level = 30, completed = {}, inLog = {} }, QM.Logic.Rules.defaults)
ok(okr2 == false and rule2 == "gray", "Rules rejects a quest more than grayCutoff levels below")

-- ZoneFeed eligibility for 1179 by faction.
local entry = { id = 1179, req = 28, lvl = 30, max = 0, available = "yes" }
local function ctxFor(faction, race)
    return { level = 30, gray = ZF.zoneFeedGrayLevel(30), inLog = {}, completed = {}, haveCompletedList = true, faction = faction, race = race, class = "WARRIOR" }
end
local eH, whyZH = ZF.zoneFeedEligible(entry, ctxFor("H", "Orc"))
ok(eH == false, "ZoneFeed rejects 1179 for Horde (" .. tostring(whyZH) .. ")")
local eA = ZF.zoneFeedEligible(entry, ctxFor("A", "Dwarf"))
ok(eA == true, "ZoneFeed accepts 1179 for Alliance at level 30")

-- Candidates: rules run before the cutoff.
local game = io.open(REPO .. "/Questmeister/Data/Game.lua", "rb"):read("*a")
local body = game:match("function G%.Candidates%(max%).-\nend")
local iFilter = body and body:find("zf.filterCandidates(out)", 1, true)
local iCut = body and body:find("while #out > max", 1, true)
ok(iFilter and iCut and iFilter < iCut, "G.Candidates filters with the rules before the nearest-N cutoff")
local zsrc = io.open(REPO .. "/Questmeister/ZoneFeed.lua", "rb"):read("*a")
local filt = zsrc:match("function ZF%.filterCandidates%(list%).-\nend")
ok(filt and filt:find("Rules.Check", 1, true) and filt:find("Eligible.Check", 1, true), "candidate filter applies Rules.Check and Eligible.Check")


-- Live prerequisite and exclusive checks in ZF.zoneFeedEligible.
local function ctxWith(completed)
    return { level = 30, gray = ZF.zoneFeedGrayLevel(30), inLog = {}, completed = completed or {}, haveCompletedList = true,
             faction = "A", race = "Dwarf", class = "SHAMAN" }
end
local f58 = Own.Facts(58)
ok(f58 and ((f58.prereqsAny and f58.prereqsAny[1] == 57) or (f58.prereqsAll and f58.prereqsAll[1] == 57)), "58 lists quest 57 as a prerequisite")
local e58, why58 = ZF.zoneFeedEligible({ id = 58 }, ctxWith({}))
ok(e58 == false and why58 == "prereq", "ZoneFeed rejects 58 when 57 is not completed (" .. tostring(why58) .. ")")
local e58b = ZF.zoneFeedEligible({ id = 58 }, ctxWith({ [57] = true }))
ok(e58b == true, "ZoneFeed accepts 58 once 57 is completed")
local r58, rr58 = QM.Logic.Rules.Check(f58, { level = 30, completed = {}, inLog = {} }, QM.Logic.Rules.defaults)
ok(r58 == false and rr58 == "prereq" and e58 == r58, "ZoneFeed and Rules.Check agree that 58 is prereq-locked")
local f8168 = Own.Facts(8168)
ok(f8168 and f8168.exclusive and #f8168.exclusive > 0, "8168 lists exclusive quests")
local e8168, why8168 = ZF.zoneFeedEligible({ id = 8168 }, ctxWith({ [8105] = true }))
ok(e8168 == false and why8168 == "exclusive", "ZoneFeed rejects 8168 when 8105 is completed (" .. tostring(why8168) .. ")")
local e8168b = ZF.zoneFeedEligible({ id = 8168 }, ctxWith({}))
ok(e8168b == true, "ZoneFeed accepts 8168 when no exclusive quest is completed")


-- Live zone feed and candidate lists: locked quests must not take places in other zones,
-- and G.Candidates(60) must return only quests that pass the rules.
do
    local L = dofile(REPO .. "/tools/layers_load.lua")
    local QM2 = { NAV = {} }
    _G.Questmeister = {}
    _G.QUESTMEISTER_DB = { settings = {} }
    _G.C_QuestLog = { GetAllCompletedQuestIDs = function() return {} end, IsQuestFlaggedCompleted = function() return false end }
    _G.C_Map = {
        GetBestMapForUnit = function() return 1453 end,
        GetPlayerMapPosition = function() return { GetXY = function() return 0.62, 0.72 end } end,
        GetMapInfo = function(m) return { name = "Map " .. tostring(m), mapType = 3 } end,
        GetWorldPosFromMapPos = function(m, p) return 0, { x = (p.x or 0.5) * 1000, y = (p.y or 0.5) * 1000 } end,
    }
    _G.CreateVector2D = function(x, y) return { x = x, y = y } end
    _G.UnitLevel = function() return 30 end
    _G.UnitFactionGroup = function() return "Alliance", "Alliance" end
    _G.UnitRace = function() return "Dwarf", "Dwarf" end
    _G.UnitClass = function() return "Shaman", "SHAMAN", 7 end
    local function loadFile(rel) assert(loadfile(REPO .. "/Questmeister/" .. rel))("Questmeister", QM2) end
    loadFile("Core.lua")
    for _, rel in ipairs({ "Core/Events.lua", "Core/Bus.lua", "Data/Entities.lua", "Data/AreaMaps.lua", "Data/Rates.lua",
        "Data/History.lua", "Data/GuideFavorData.lua", "Data/Sources/GuideFavor.lua", "Data/Gen/Manifest.lua", "Data/Gen/Lookups.lua" }) do
        loadFile(rel)
    end
    for _, z in ipairs(QM2.Data.Gen.Manifest.zones) do loadFile("Data/Gen/Zone_" .. tostring(z) .. ".lua") end
    for _, rel in ipairs({ "Data/Sources/Own.lua", "Data/Sources/Player.lua", "Data/Data.lua", "Data/Game.lua",
        "Logic/Ask.lua", "Logic/Settings.lua", "Logic/Eligible.lua", "Logic/Rules.lua", "Logic/Learn.lua",
        "Logic/Estimate.lua", "Logic/Bundles.lua", "Logic/Stall.lua", "Logic/Explain.lua", "Logic/Optimizer.lua" }) do
        loadFile(rel)
    end
    QM2.dungeonQuestsIncluded = function() return false end
    QM2.eliteGoesLast = function() return false end
    QM2.firstId = function(t) return type(t) == "table" and t[1] or nil end
    QM2.gearSafeForElites = function() return false end
    QM2.questGiverStop = function() return nil end
    QM2.questReadyForTurnIn = function() return false end
    QM2.questZoneKey = function() return nil end
    QM2.readLiveQuestLog = function() return {} end
    QM2.routeQuestLogRow = function() end
    QM2.turnInStopFor = function() return nil end
    QM2.playerLevelNow = function() return 30 end
    loadFile("ZoneFeed.lua")
    local ZF2, Own2, Rules2 = QM2.ZF, QM2.Data.Own, QM2.Logic.Rules
    ZF2.zoneFeedEnsureCatalog()
    while ZF2.zoneFeedCache.building do ZF2.zoneFeedBuildStep() end
    local res = ZF2.zoneFeedCompute({})
    local state = { level = 30, completed = {}, inLog = {} }
    local function lockedByChain(qid)
        local f = Own2.Facts(qid)
        if not f then return false end
        local okr, why = Rules2.Check(f, state, Rules2.defaults)
        return (not okr) and (why == "prereq" or why == "exclusive")
    end
    local curLocked, curN = 0, #(res.current or {})
    for _, rec in ipairs(res.current or {}) do if lockedByChain(rec.questID) then curLocked = curLocked + 1 end end
    ok(curN > 0 and curLocked == 0, "Stormwind current-zone picks contain no prereq-locked or exclusive quests (" .. curN .. " picks, " .. curLocked .. " locked)")
    local topLocked, topN, groups = 0, 0, 0
    for _, g in ipairs(res.others or {}) do
        groups = groups + 1
        for i, rec in ipairs(g.rows or {}) do
            if i <= ZF2.ZONE_FEED_TOP_OTHER then
                topN = topN + 1
                if lockedByChain(rec.questID) then topLocked = topLocked + 1 end
            end
        end
    end
    ok(groups > 0 and topLocked == 0, "top-" .. ZF2.ZONE_FEED_TOP_OTHER .. " places in other zones hold no prereq-locked or exclusive quests (" .. topN .. " places in " .. groups .. " zones, " .. topLocked .. " locked)")
    local cands = QM2.Data.Game.Candidates(60)
    ok(type(cands) == "table" and #cands > 0 and #cands <= 60, "G.Candidates(60) returns between 1 and 60 candidates (" .. tostring(cands and #cands) .. ")")
    local bad = 0
    for _, c in ipairs(cands or {}) do
        local f = Own2.Facts(c.questId)
        if not f or not Rules2.Check(f, state, Rules2.defaults) then bad = bad + 1 end
    end
    ok(bad == 0, "every G.Candidates(60) result passes Rules.Check (" .. bad .. " rejected)")
end

io.write(string.format("%d passed, %d failed\n", passed, failed))
if failed > 0 then os.exit(1) end
