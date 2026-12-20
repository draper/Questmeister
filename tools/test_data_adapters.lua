-- Data adapters: Own quest facts, player state, and the Data port over the bus.
-- Usage: lua5.1 tools/test_data_adapters.lua <repo>

local REPO = arg[1] or "."
local passed, failed = 0, 0
local function ok(cond, name)
    if cond then passed = passed + 1 io.write("PASS ", name, "\n")
    else failed = failed + 1 io.write("FAIL ", name, "\n") end
end
local load = dofile(REPO .. "/tools/layers_load.lua")
local QM = load(REPO)
local E, Bus = QM.Entities, QM.Bus

local Own, P, D = QM.Data.Own, QM.Data.Player, QM.Data.Port

local f = Own.Facts(1179)
local fOk, fErr = E.Check("QuestFacts", f or {})
ok(f and fOk, "facts fit QuestFacts " .. tostring(fErr or ""))
ok(f.level == 30 and f.requiredLevel == 28 and f.name == "The Brassbolts Brothers", "level, required level and name")
ok(f.giver and f.giver.actor == "npc:2092" and f.giver.uiMapId == 1455, "giver with actor and map")
ok(f.turnIn and f.turnIn.actor == "npc:4453" and f.turnIn.uiMapId == 1441, "turn-in actor and map")
ok(type(f.objectiveLines) == "string" and #f.objectiveLines > 0, "objective text exposed")

local f7 = Own.Facts(7)
ok(f7 and f7.name == "Kobold Camp Cleanup" and f7.level == 2, "quest 7 decoded from compiled tables")
local zr = Own.ZoneRange(1429)
ok(zr and zr.min and zr.max and zr.n > 10, "Own.ZoneRange computes zone level span")

-- Player state adapter
local api = {
    level = function() return 30 end,
    xp = function() return 12000 end, xpMax = function() return 44300 end, rested = function() return 5000 end,
    class = function() return "SHAMAN" end,
    race = function() return "Dwarf" end,
    faction = function() return "Alliance" end,
    position = function() return { uiMapId = 1455, x = 0.72, y = 0.93 } end,
    questLog = function() return { { id = 1179, complete = false, progress = { { have = 0, need = 1 } } } } end,
    completed = function() return { [7] = true } end,
    talents = function() return "0/21/0" end,
    charKey = function() return "Knore-" end,
    now = function() return 1000 end,
}
local st = P.Read(api, {})
ok(st.level == 30 and st.xp == 12000 and st.xpMax == 44300 and st.rested == 5000, "player state reads level, xp and rested")
ok(st.completed[7] == true and st.questLog[1].id == 1179, "player state reads completed and quest log")

-- Data port over the bus
local gotF, gotP
local t1 = Bus.Subscribe("Logic", "QuestFactsLoaded", function(ev) gotF = ev end)
local t2 = Bus.Subscribe("Logic", "PlayerStateLoaded", function(ev) gotP = ev end)
D.Start({ playerApi = api, store = {}, charKey = api.charKey })
Bus.Publish("Logic", "QuestFactsRead", { questIds = { 1179, 7, 999999 }, requestId = "r1" })
ok(gotF and #gotF.facts == 2 and gotF.missing and gotF.missing[1] == 999999, "Data port serves QuestFactsRead from Own")
Bus.Publish("Logic", "PlayerStateRead", { requestId = "r2" })
ok(gotP and gotP.level == 30 and gotP.requestId == "r2", "Data port serves PlayerStateRead")
Bus.Unsubscribe(t1)
Bus.Unsubscribe(t2)
D.Stop()

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
