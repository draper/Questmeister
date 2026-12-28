-- Permanent gate over every compiled quest: faction masks, class quests,
-- and library books that end in both capitals.
-- Usage: lua5.1 tools/test_faction_overlap.lua <repo>
--
-- Items left as designed:
-- 4. A quest already in the player's live quest log is real. Eligible.Check
--    returns true for it even when the compiled faction, race, or class
--    would hide the pickup.
-- 5. The same live-log trust applies when the compiled row is marked
--    unavailable. The log is the authority for a quest the player holds.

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
local Own = QM.Data.Own
local Eligible = QM.Logic.Eligible

local alliance = { level = 60, faction = "A", race = "Human", class = "MAGE" }
local horde = { level = 60, faction = "H", race = "Scourge", class = "MAGE" }

local function questOf(f)
    return {
        id = f.questId,
        minLevel = f.requiredLevel,
        faction = f.faction,
        races = f.races,
        classes = f.classes,
        available = f.available,
    }
end

-- Every compiled row carries A, H, or AH.
local total, missing, bad = 0, 0, 0
local function setSide(factionName)
    Own.playerSide = factionName == "Alliance" and "A" or (factionName == "Horde" and "H" or nil)
    Own.Reset()
end
for qid = 1, 100000 do
    local raw = Own.Row(qid)
    if raw then
        total = total + 1
        local f = Own.Facts(qid)
        if not f or (f.faction ~= "A" and f.faction ~= "H" and f.faction ~= "AH") then
            missing = missing + 1
        end
        if f and f.faction == "H" and f.available ~= "no" then
            if Eligible.Check(questOf(f), alliance, { inLog = false }) then
                bad = bad + 1
            end
        end
        if f and f.faction == "A" and f.available ~= "no" then
            if Eligible.Check(questOf(f), horde, { inLog = false }) then
                bad = bad + 1
            end
        end
    end
end
ok(total == 6094, "the gate reads all 6094 compiled quests")
ok(missing == 0, "every compiled quest carries faction A, H, or AH")
ok(bad == 0, "no one-faction quest stays available to the other faction")

local CLASS = {
    [26] = "A", [27] = "H",
    [4736] = "A", [4737] = "H",
    [4967] = "H", [4968] = "A",
}
for qid, fac in pairs(CLASS) do
    local f = Own.Facts(qid)
    ok(f and f.faction == fac, "class quest " .. qid .. " follows its giver, not the swapped capital mask")
end
ok(Own.Facts(8871).faction == "A" and Own.Facts(8872).faction == "A" and Own.Facts(8993).faction == "A",
    "holiday quests 8871, 8872, and 8993 keep the Alliance race mask")

local fest = Own.Facts(8870)
ok(fest and fest.faction == "A" and fest.turnIn and fest.turnIn.uiMapId == 1455,
    "The Lunar Festival 8870 turns in at the Ironforge harbinger")

local antonidas = Own.Facts(79091)
ok(antonidas and antonidas.faction == "A" and antonidas.turnIn and antonidas.turnIn.uiMapId == 1453,
    "Archmage Antonidas ends only at Garion Wendell in Stormwind")

local function turnMap(qid, factionName)
    setSide(factionName)
    local f = Own.Facts(qid)
    return f and f.turnIn and f.turnIn.uiMapId, f and f.giver and f.giver.uiMapId, f
end

local aTurn, aGiver, aFacts = turnMap(78147, "Alliance")
ok(aFacts and aFacts.faction == "AH", "Crimes Against Anatomy is open to both factions")
ok(aTurn == 1453 and aGiver == 1453, "Alliance turns Crimes Against Anatomy in to Garion Wendell in Stormwind")
ok(Eligible.Check(questOf(aFacts), alliance, { inLog = false }) == true, "Alliance can take Crimes Against Anatomy")

local hTurn, hGiver, hFacts = turnMap(78147, "Horde")
ok(hTurn == 1458 and hGiver == 1458, "Horde turns Crimes Against Anatomy in to Owen Thadd in Undercity")
ok(Eligible.Check(questOf(hFacts), horde, { inLog = false }) == true, "Horde can take Crimes Against Anatomy")

local pTurn = turnMap(84395, "Alliance")
ok(pTurn == 1453, "Alliance turns Undead Potatoes in to Jennea Cannon in Stormwind")
local oTurn = turnMap(84395, "Horde")
ok(oTurn == 1458, "Horde turns Undead Potatoes in to Oran Snakewrithe in Undercity")
ok(turnMap(84397, "Horde") == 1458 and turnMap(84401, "Alliance") == 1453,
    "the other Stormwind book quests use the same two librarians")

-- Designed behavior: a quest in the live log stays eligible.
setSide("Alliance")
local held = Own.Facts(26)
ok(held and held.faction == "A", "quest 26 is the Alliance druid lesson")
ok(Eligible.Check(questOf(held), horde, { inLog = true }) == true,
    "a quest already in the live log stays eligible when the compiled faction differs")
local unavailable = Own.Facts(8870)
ok(unavailable and unavailable.available == "no", "holiday quest 8870 is marked unavailable for pickup")
ok(Eligible.Check(questOf(unavailable), horde, { inLog = true }) == true,
    "a quest already in the live log stays eligible when the compiled row is unavailable")

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then
    os.exit(1)
end
