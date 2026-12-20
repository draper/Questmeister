-- QuestCandidatesRead through the Data port: the player's zone map reaches QuestCandidatesLoaded
-- as uiMapId (from the source's second value, else from a current-zone row), and each row keeps
-- its own zone name and map.
-- Usage: lua5.1 tools/<this file> <repo>

local REPO = arg[1] or "."
local passed, failed = 0, 0
local function ok(cond, name)
    if cond then passed = passed + 1 io.write("PASS ", name, "\n")
    else failed = failed + 1 io.write("FAIL ", name, "\n") end
end
local load = dofile(REPO .. "/tools/layers_load.lua")
local QM = load(REPO)

local second
local rows = {
    { questId = 11, minutes = 2, zone = "Elwynn Forest", uiMapId = 1429, current = true },
    { questId = 12, minutes = 6, zone = "Westfall", uiMapId = 1436 },
}
QM.Data.Port.Start({ candidates = function() return rows, second end })
local logic = QM.Bus.Port("Logic")
local got
logic.Subscribe("QuestCandidatesLoaded", function(m) got = m end)

second = 1429
logic.Publish("QuestCandidatesRead", { max = 40, requestId = 1 })
ok(got and got.uiMapId == 1429, "zone map from the source's second value")
ok(got and #got.candidates == 2 and got.candidates[2].zone == "Westfall" and got.candidates[2].uiMapId == 1436,
   "rows keep their zone name and map")

second = nil
got = nil
logic.Publish("QuestCandidatesRead", { max = 40, requestId = 2 })
ok(got and got.uiMapId == 1429, "zone map from a current-zone row when the source gives none")

second = { uiMapId = 1426 }
got = nil
logic.Publish("QuestCandidatesRead", { max = 40, requestId = 3 })
ok(got and got.uiMapId == 1426, "zone map given as a place")

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
