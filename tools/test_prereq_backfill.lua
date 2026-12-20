-- Prerequisite backfill: chain quests such as 91738 An Apple Treat (after 91736 Applejack Still)
-- are hidden until the prerequisite is completed, and optional breadcrumb quests stay open.
-- Usage: lua5.1 tools/test_prereq_backfill.lua [repo]
local REPO = arg[1] or "."
local passed, failed = 0, 0
local function ok(cond, name)
    if cond then passed = passed + 1; io.write("PASS ", name, "\n")
    else failed = failed + 1; io.write("FAIL ", name, "\n") end
end

local load = dofile(REPO .. "/tools/layers_load.lua")
local QM = load(REPO)
QM.public = function(v) return v end
QM.db = function() return { settings = {} } end
CreateFrame = function() return { RegisterEvent = function() end, SetScript = function() end, Hide = function() end, Show = function() end } end
local zfChunk = assert(loadfile(REPO .. "/Questmeister/ZoneFeed.lua"))
zfChunk("Questmeister", QM)
local Own, Rules, E, ZF = QM.Data.Own, QM.Logic.Rules, QM.Logic.Eligible, QM.ZF

local function rulesState(level, done)
    return { level = level, completed = done, inLog = {}, hidden = {} }
end
local function player(level, done, faction, race, class)
    return { level = level, completed = done, faction = faction, race = race, class = class }
end
local function zctx(level, done, faction, race, class)
    return { level = level, gray = ZF.zoneFeedGrayLevel(level), inLog = {}, completed = done,
        haveCompletedList = true, faction = faction, race = race, class = class }
end

-- 91738 An Apple Treat needs 91736 Applejack Still.
local f = Own.Facts(91738)
ok(f and f.prereqsAll and f.prereqsAll[1] == 91736 and #f.prereqsAll == 1, "91738 lists 91736 as its prerequisite")
-- Selection hands Eligible the quest record, which carries its prerequisites.
local quest = { id = 91738, minLevel = f.requiredLevel, faction = f.faction, races = f.races, classes = f.classes,
    prereqsAll = f.prereqsAll, prereqsAny = f.prereqsAny }
local entry = { id = 91738, req = f.requiredLevel, lvl = f.level, max = 0, available = f.available }

local rok, rwhy = Rules.Check(f, rulesState(10, {}), Rules.defaults)
ok(rok == false and rwhy == "prereq", "Rules.Check rejects 91738 before 91736 is completed (" .. tostring(rwhy) .. ")")
local eok, ewhy = E.Check(quest, player(10, {}, "A", "Human", "WARRIOR"), {})
ok(eok == false and ewhy == "prereq", "Eligible.Check rejects 91738 before 91736 is completed (" .. tostring(ewhy) .. ")")
local zok, zwhy = ZF.zoneFeedEligible(entry, zctx(10, {}, "A", "Human", "WARRIOR"))
ok(zok == false, "Zone Feed hides 91738 before 91736 is completed (" .. tostring(zwhy) .. ")")

local done = { [91736] = true }
ok(Rules.Check(f, rulesState(10, done), Rules.defaults) == true, "Rules.Check accepts 91738 once 91736 is completed")
ok(E.Check(quest, player(10, done, "A", "Human", "WARRIOR"), {}) == true, "Eligible.Check accepts 91738 once 91736 is completed")
local zok2, zwhy2 = ZF.zoneFeedEligible(entry, zctx(10, done, "A", "Human", "WARRIOR"))
ok(zok2 == true, "Zone Feed offers 91738 once 91736 is completed (" .. tostring(zwhy2) .. ")")
ok(E.Check(quest, player(10, {}, "A", "Human", "WARRIOR"), { inLog = true }) == true, "Eligible.Check keeps 91738 when it is already in the quest log")

-- Optional breadcrumbs stay open: 788 Cutting Teeth after 4641, 808 and 826 after 805.
for _, id in ipairs({ 788, 808, 826 }) do
    local b = Own.Facts(id)
    ok(b and not b.prereqsAll and not b.prereqsAny, id .. " " .. tostring(b and b.name) .. " has no prerequisite")
end

-- Any-of prerequisites: 94792 Taming the Beast (Elwynn) after one of 6084, 6063, 94007.
local t = Own.Facts(94792)
ok(t and t.prereqsAny and #t.prereqsAny == 3 and not t.prereqsAll, "94792 lists three alternative prerequisites")
local tok, twhy = Rules.Check(t, rulesState(10, {}), Rules.defaults)
ok(tok == false and twhy == "prereq", "Rules.Check rejects 94792 with none of its prerequisites completed")
ok(Rules.Check(t, rulesState(10, { [6063] = true }), Rules.defaults) == true, "Rules.Check accepts 94792 after 6063")

-- PvP Season Journey weeks are tagged PvP and follow the previous week.
for _, id in ipairs({ 96916, 96917, 96918, 96919, 96920, 96921 }) do
    local p = Own.Facts(id)
    ok(p and p.tag == "pvp", id .. " is tagged pvp")
    ok(p and p.prereqsAll and p.prereqsAll[1] == id - 1, id .. " requires " .. (id - 1))
end

io.write(string.format("%d passed, %d failed\n", passed, failed))
os.exit(failed == 0 and 0 or 1)
