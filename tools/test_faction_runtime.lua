-- Runtime faction path: unknown at load, then Alliance, then a Horde-to-Alliance switch.
-- Usage: lua5.1 tools/test_faction_runtime.lua <repo>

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
    local o, a, b, c = pcall(fn, ...)
    if o then return a, b, c end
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
assert(loadfile(REPO .. "/Questmeister/Data/Game.lua"))("Questmeister", QM)

local Own = QM.Data.Own
local Eligible = QM.Logic.Eligible
local ZF = QM.ZF
local Game = QM.Data.Game
local NAV = { finCache = { [78147] = { map = 1458 } }, whoCache = {}, TL = { classCache = { key = "old" } } }
QM.NAV = NAV

local factionName, raceToken = nil, nil
UnitFactionGroup = function() return factionName end
UnitRace = function() return raceToken, raceToken end
UnitClass = function() return "Mage", "MAGE" end

local function questOf(f)
    return {
        id = f.questId, minLevel = f.requiredLevel, faction = f.faction,
        races = f.races, classes = f.classes, available = f.available,
    }
end

-- Load with faction and race still unknown. Horde quests stay hidden, and the
-- library book does not keep the compiled Undercity librarian.
factionName, raceToken = nil, nil
Own.playerSide = nil
Own.Reset()
local side = ZF.zoneFeedPlayerIdentity()
ok(side == nil, "faction stays unknown when the client has not answered yet")
local ziz = Own.Facts(1483)
ok(ziz and ziz.faction == "H", "Ziz Fizziks stays a Horde quest")
ok(Eligible.Check(questOf(ziz), { level = 30, faction = side, race = raceToken, class = "MAGE" }, { inLog = false }) == false,
    "Ziz Fizziks is hidden while faction is unknown")
local bookUnknown = Own.Facts(78147)
ok(bookUnknown and bookUnknown.turnIn == nil and bookUnknown.giver == nil,
    "Crimes Against Anatomy has no capital while faction is unknown")

-- Faction becomes Alliance. The same session must drop the Horde quest and
-- move the book to Stormwind.
factionName, raceToken = "Alliance", "Dwarf"
Game.RefreshFaction()
side = ZF.zoneFeedPlayerIdentity()
ok(side == "A" and Own.playerSide == "A", "Alliance is known after the client answers")
ok(Eligible.Check(questOf(Own.Facts(1483)), { level = 30, faction = side, race = "Dwarf", class = "MAGE" }, { inLog = false }) == false,
    "an Alliance Dwarf is not offered Ziz Fizziks")
local bookA = Own.Facts(78147)
ok(bookA and bookA.giver and bookA.giver.uiMapId == 1453 and bookA.turnIn and bookA.turnIn.uiMapId == 1453,
    "Alliance picks up and turns in Crimes Against Anatomy in Stormwind")
ok(bookA.giver.actor == "npc:211033" and bookA.turnIn.actor == "npc:211033",
    "Alliance uses Garion Wendell for Crimes Against Anatomy")
ok(NAV.finCache[78147] == nil, "RefreshFaction clears the turn-in cache")

-- Race can answer before UnitFactionGroup. A Dwarf is Alliance.
factionName, raceToken = nil, "Dwarf"
Own.playerSide = nil
Own.Reset()
ok(ZF.zoneFeedPlayerIdentity() == "A", "a Dwarf is Alliance when UnitFactionGroup is still empty")
ok(Own.Facts(78147).turnIn.uiMapId == 1453, "race fallback still sends the book to Stormwind")

-- Character switch: Horde, then Alliance. The previous side must not stick.
factionName, raceToken = "Horde", "Scourge"
Game.RefreshFaction()
ok(Own.Facts(78147).turnIn.uiMapId == 1458, "Horde turns the book in to Owen Thadd in Undercity")
ok(Eligible.Check(questOf(Own.Facts(1483)), { level = 30, faction = "H", race = "Scourge", class = "MAGE" }, { inLog = false }) == true,
    "a Horde player can take Ziz Fizziks")
NAV.finCache[78147] = { map = 1458 }
factionName, raceToken = "Alliance", "Human"
Game.RefreshFaction()
ok(Own.playerSide == "A", "character switch replaces the Horde side")
ok(Own.Facts(78147).turnIn.uiMapId == 1453, "after the switch the book resolves to Stormwind")
ok(Eligible.Check(questOf(Own.Facts(1483)), { level = 30, faction = Own.playerSide, race = "Human", class = "MAGE" }, { inLog = false }) == false,
    "after the switch Ziz Fizziks stays hidden")
ok(NAV.finCache[78147] == nil, "character switch clears the cached Undercity turn-in")

local fest = Own.Facts(8871)
ok(fest and fest.faction == "A" and fest.turnIn and fest.turnIn.uiMapId == 1453,
    "Lunar Festival 8871 turns in at the Stormwind harbinger")
local darn = Own.Facts(8872)
ok(darn and darn.turnIn and darn.turnIn.uiMapId == 1457, "Lunar Festival 8872 turns in at the Darnassus harbinger")
local gift = Own.Facts(8993)
ok(gift and gift.faction == "A" and gift.giver and gift.giver.uiMapId == 1453 and gift.turnIn.uiMapId == 1453,
    "Gift Giving 8993 starts and ends with Kwee Q. Peddlefeet in Stormwind")
ok(Own.Facts(1483).available ~= "no", "ForeverTavern still lists Ziz Fizziks, so 1483 stays available")

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then
    os.exit(1)
end
