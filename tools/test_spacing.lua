-- Search time between kills from spawn spacing (game data), sparse vs dense camps; bare
-- /qm engine only reports the state; objective progress comes from the current character's log.
-- Usage: lua5.1 tools/test_spacing.lua <repo>

local REPO = arg[1] or "."
local passed, failed = 0, 0
local function ok(cond, name)
    if cond then passed = passed + 1 io.write("PASS ", name, "\n")
    else failed = failed + 1 io.write("FAIL ", name, "\n") end
end
local load = dofile(REPO .. "/tools/layers_load.lua")
local QM = load(REPO)
local W = dofile(REPO .. "/tools/optimizer_world.lua")
W.Attach(QM)
local L = QM.Logic
local E, Opt = L.Estimate, L.Optimizer

local w = W.World(3)
local z = W.Zone(w, 1, "Duskwood", 0, 0, 28, 32)
local npc = W.Npc(w, z, 0.5, 0.5)
local site = W.Spot(z, 0.55, 0.5)
local dense = W.Quest(w, { name = "Dense Camp", level = 30, xp = 2000, giver = npc,
    objectives = { { type = "monster", count = 20, level = 30, site = site, spawns = 30 } } })
local sparse = W.Quest(w, { name = "Plague Spreaders", level = 30, xp = 2000, giver = npc,
    objectives = { { type = "monster", count = 20, level = 30, site = site, spawns = 30 } } })
dense.objectives[1].spawnSpacingYards = 15
sparse.objectives[1].spawnSpacingYards = 160

ok(E.SearchSeconds(dense.objectives[1]) < E.SearchSeconds(sparse.objectives[1]), "a sparse camp has a longer search between kills")
ok(E.SearchSeconds({}) == L.Learn.SEARCH, "unknown spacing keeps the flat search")
ok(E.SearchSeconds({ spawnSpacingYards = 1 }) == E.SEARCH_MIN and E.SearchSeconds({ spawnSpacingYards = 5000 }) == E.SEARCH_MAX,
   "search time is clamped")

local function ctx(log, progress)
    return { level = 30, xp = 0, xpMax = E.LEVEL_XP[30], rested = 0, position = W.Spot(z, 0.5, 0.5), uiMapId = 1, cells = {},
             who = {}, favor = {}, progress = progress or {}, inLog = log or {}, complete = {}, completed = {}, hidden = {},
             travelFactor = function() return 1 end, legCache = {} }
end
local sd, ss = E.Quest(dense, ctx()), E.Quest(sparse, ctx())
ok(ss.minutes.objective > sd.minutes.objective * 1.2,
   string.format("the sparse kill quest takes longer than the dense one (%.1f vs %.1f min)", ss.minutes.objective, sd.minutes.objective))
ok(ss.xpPerMin < sd.xpPerMin, "so the sparse kill quest scores lower per minute")
local fd = E.FarmRate(30, false, ctx(), dense.objectives[1])
local fs = E.FarmRate(30, false, ctx(), sparse.objectives[1])
ok(fs < fd, "the farming rate uses the spacing too")

-- Progress is read from the player state of the character logged in, never stored across characters.
local fresh = E.Quest(sparse, ctx({ [sparse.questId] = true }, {}))
local partial = E.Quest(sparse, ctx({ [sparse.questId] = true }, { [sparse.questId] = { 8 } }))
ok(partial.minutes.objective < fresh.minutes.objective, "8 of 20 done lowers the remaining work")
local again = E.Quest(sparse, ctx({ [sparse.questId] = true }, {}))
ok(math.abs(again.minutes.objective - fresh.minutes.objective) < 1e-9, "another character with no progress starts from 0")

-- Gray quests (Westfall at level 30) are left out and sunk in the tracker order.
local wf = W.Quest(w, { name = "Westfall Delivery", level = 15, xp = 900, giver = npc, objectives = {} })
local facts = { dense, sparse, wf }
local cands = {}
for _, f in ipairs(facts) do cands[#cands + 1] = { questId = f.questId, minutes = 2 } end
local plan = Opt.Compute({ player = { key = "char:2", level = 30, xp = 0, xpMax = E.LEVEL_XP[30], rested = 0,
    position = W.Spot(z, 0.5, 0.5), questLog = {}, completed = {}, abandoned = {} },
    facts = facts, candidates = cands, cells = {}, favor = {}, uiMapId = 1, now = 0 })
local gray, sunk = false, false
for _, x in ipairs(plan.filtered) do if x.questId == wf.questId and x.rule == "gray" then gray = true end end
for _, q in ipairs(plan.sunk or {}) do if q == wf.questId then sunk = true end end
ok(gray, "a level 15 Westfall quest is gray-filtered at level 30")
ok(sunk, "and is in the sunk list sent to the tracker")
for _, q in ipairs(plan.order) do ok(q ~= wf.questId, "the gray quest is not in the engine order") end

-- Level 30: gray level 22. A level 23-24 quest is gray by the game's rule too.
for _, ql in ipairs({ 22, 23, 24 }) do
    local q = W.Quest(w, { name = "Low " .. ql, level = ql, xp = 900, giver = npc, objectives = {} })
    local okr, rule = L.Rules.Check(q, { level = 30, completed = {}, inLog = {} }, L.Rules.Merge({}))
    ok(not okr and rule == "gray", "a level " .. ql .. " quest is gray at level 30")
end

-- In a capital city the baseline comes from a real nearby farm spot, travel counted.
local spots = {
    { rate = 500, legMin = 1, location = { uiMapId = 1453 }, here = true, name = "City guard" },
    { rate = 400, legMin = 15, location = { uiMapId = 1434 }, here = false, name = "Stranglethorn cats", where = "Stranglethorn Vale" },
}
local rate, spot, here = Opt.Baseline(spots, { level = 30, uiMapId = 1453, cells = {} })
ok(spot and spot.name == "Stranglethorn cats" and here == false, "in Stormwind the baseline is a farm spot outside the city")
ok(math.abs(rate - 400 * 60 / 75) < 1e-6, "and counts the travel to it")
local rate2, spot2, here2 = Opt.Baseline(spots, { level = 30, uiMapId = 1431, cells = {} })
ok(spot2 and here2 == false and spot2.name == "Stranglethorn cats", "outside a city, with no spot in the zone, the nearby spot is used")
local spots3 = { { rate = 300, legMin = 0, location = { uiMapId = 1431 }, here = true, name = "Duskwood wolves" } }
local _, spot3, here3 = Opt.Baseline(spots3, { level = 30, uiMapId = 1431, cells = {} })
ok(here3 == true and spot3.name == "Duskwood wolves", "a spot in the current zone is farming here")

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
