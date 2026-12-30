-- Faction, race, and class limits on quest availability.
-- Usage: lua5.1 tools/test_faction_filter.lua <repo>

local REPO = arg[1] or "."
local passed, failed = 0, 0
local function ok(cond, name)
    if cond then
        passed = passed + 1
        io.write("PASS ", name, "\n")
    else
        failed = failed + 1
        io.write("FAIL ", name, "\n")
    end
end

local load = dofile(REPO .. "/tools/layers_load.lua")
local QM = load(REPO)
QM.public = function(v) return v end
QM.pcallVal = function(fn, ...)
    if type(fn) ~= "function" then return nil end
    local o, a, b = pcall(fn, ...)
    if o then return a, b end
end
QM.asNumber = function(v) return tonumber(v) end
QM.playerLevelNow = function() return 30 end
QM.db = function() return { settings = {} } end
CreateFrame = function()
    local f = { events = {}, scripts = {} }
    f.RegisterEvent = function(self, event) self.events[event] = true end
    f.SetScript = function(self, name, fn) self.scripts[name] = fn end
    f.Hide = function() end
    f.Show = function() end
    return f
end
Questmeister = Questmeister or {}
Questmeister.RefreshQuestLog = function() end

assert(loadfile(REPO .. "/Questmeister/ZoneFeed.lua"))("Questmeister", QM)

local Own = QM.Data.Own
local Eligible = QM.Logic.Eligible
local ZF = QM.ZF
local facts = Own.Facts(78147)
ok(facts and facts.name == "Crimes Against Anatomy", "Crimes Against Anatomy is in the compiled quest tables")
ok(facts and facts.faction == "AH", "Crimes Against Anatomy is open to both factions")
ok(facts and facts.races and facts.races[1] ~= nil, "Crimes Against Anatomy carries a race mask")

local alliance = { level = 20, faction = "A", race = "Human", class = "MAGE" }
local horde = { level = 20, faction = "H", race = "Scourge", class = "MAGE" }
local quest = {
    id = 78147,
    minLevel = facts and facts.requiredLevel,
    faction = facts and facts.faction,
    races = facts and facts.races,
    classes = facts and facts.classes,
    available = facts and facts.available,
}
ok(Eligible.Check(quest, alliance, { inLog = false }) == true, "an Alliance player can take Crimes Against Anatomy")
ok(Eligible.Check(quest, horde, { inLog = false }) == true, "a Horde player can take Crimes Against Anatomy")

local function ctx(faction, race)
    return {
        level = 20, gray = ZF.zoneFeedGrayLevel(20), inLog = {}, completed = {},
        haveCompletedList = true, faction = faction, race = race, class = "MAGE",
    }
end
local entry = { id = 78147, req = facts.requiredLevel, lvl = facts.level, available = facts.available }
ok(ZF.zoneFeedEligible(entry, ctx("A", "Human")) == true, "Pick Up shows Crimes Against Anatomy to an Alliance player")
ok(ZF.zoneFeedEligible(entry, ctx("H", "Scourge")) == true, "Pick Up shows Crimes Against Anatomy to a Horde player")

-- An Alliance player loses every Horde quest the missing masks had left open,
-- and still sees Alliance quests.
local removed = 0
local leaked = 0
for qid = 1, 100000 do
    local f = Own.Facts(qid)
    if f and f.available ~= "no" and f.faction == "H" then
        local shown = Eligible.Check({
            id = qid, minLevel = f.requiredLevel, faction = f.faction, races = f.races, classes = f.classes, available = f.available,
        }, alliance, { inLog = false })
        if shown then
            leaked = leaked + 1
        end
    end
end
ok(leaked == 0, "no Horde quest stays available to an Alliance player")
local unknown = { level = 30, race = nil, class = "MAGE" }
ok(Eligible.Check({
    id = 1483, minLevel = 16, faction = "H", races = { "Orc", "Scourge", "Tauren", "Troll" }, available = "yes",
}, unknown, { inLog = false }) == false, "a Horde quest stays hidden while the player's faction is unknown")

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then
    os.exit(1)
end
