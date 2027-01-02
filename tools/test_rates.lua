-- Execution-speed rates: Welford cells, the 0.7-1.5 clamp, keys and the play log fold.
-- Usage: lua5.1 tools/<this file> <repo>

local REPO = arg[1] or "."
local passed, failed = 0, 0
local function ok(cond, name)
    if cond then passed = passed + 1 io.write("PASS ", name, "\n")
    else failed = failed + 1 io.write("FAIL ", name, "\n") end
end
local load = dofile(REPO .. "/tools/layers_load.lua")
local QM = load(REPO)
local E, Bus = QM.Entities, QM.Bus

local R = QM.Data.Rates
local function near(a, b, eps) return type(a) == "number" and math.abs(a - b) <= (eps or 1e-6) end

ok(R.Clamp(0.5) == 0.7 and R.Clamp(2) == 1.5 and R.Clamp(1.1) == 1.1, "clamp holds factors to 0.7-1.5")
ok(R.Clamp(0 / 0) == 1 and R.Clamp(nil) == 1, "clamp turns bad numbers into 1")

local cells = {}
for _, v in ipairs({ 10, 12, 14 }) do R.Add(cells, "k", v) end
ok(cells.k.n == 3 and near(cells.k.mean, 12) and near(R.Spread(cells.k), 2), "Welford mean and spread")
ok(R.Add(cells, "k", 0 / 0) == nil and cells.k.n == 3, "NaN is ignored")

-- Few samples barely move the factor; many move it up to the clamp.
local e = R.Estimate(cells, "k", 10)
ok(near(e.factor, (3 * 1.2 + 3) / 6) and near(e.value, 10 * e.factor), "estimate blends three samples with K=3")
ok(E.Check("RateEstimate", e), "estimate fits RateEstimate")
local slow = {}
for _ = 1, 200 do R.Add(slow, "s", 40) end
ok(R.Estimate(slow, "s", 10).factor == 1.5, "a much slower player clamps at 1.5")
local fast = {}
for _ = 1, 200 do R.Add(fast, "f", 1) end
ok(R.Estimate(fast, "f", 10).factor == 0.7, "a much faster player clamps at 0.7")
ok(R.Estimate({}, "none", 10).factor == 1 and R.Estimate(cells, "k", 0).factor == 1, "no data or no model: factor 1")

ok(R.KillKey(22, 20, "elite") == "kill:+2:elite" and R.KillKey(10, 20, "normal") == "kill:-5:normal", "kill key by level gap and rank")
ok(R.KillKey(nil, 20, "rare") == "kill:+0:normal" and R.Band(23) == "21-25" and R.Band(1) == "1-5", "unknown mob level and bands")
ok(R.DeathKey(1436, 23) == "deaths:1436:21-25", "death key")
ok(R.ObjectiveKey("Knore-", 1437, 28, "0/21/2", "item") == "objective:Knore-:1437:26-30:0/21/2:item", "objective key by character, map, band, talents and type")
R.AddTravel(cells, 1429, 6, 5)
ok(near(cells["travel:1429"].mean, 1.2), "travel kept as actual over model")

-- Folding a play log.
local ev = {
    { t = 0, type = "login", char = "A", uiMapId = 1, level = 20 },
    { t = 10, type = "kill", char = "A", level = 20, mobLevel = 21, rank = "normal" },
    { t = 40, type = "kill", char = "A", level = 20, mobLevel = 21, rank = "normal" },
    { t = 60, type = "kill", char = "A", level = 20, mobLevel = 21, rank = "normal" },
    { t = 1000, type = "kill", char = "A", level = 20, mobLevel = 21, rank = "normal" },
    { t = 1030, type = "death", char = "A", level = 20, uiMapId = 1 },
    { t = 1040, type = "kill", char = "A", level = 20, mobLevel = 21, rank = "normal" },
    { t = 1100, type = "turnin", char = "A", level = 20, activeSeconds = 600, objType = "monster", objCount = 2 },
    { t = 1110, type = "progress", char = "A", level = 20, uiMapId = 1, talents = "5/0/0", objType = "item", count = 2, seconds = 60 },
    { t = 1120, type = "progress", char = "A", level = 20, uiMapId = 1, talents = "5/0/0", objType = "item", count = 1, seconds = 40 },
    { t = 1130, type = "progress", char = "A", level = 20, uiMapId = 1, talents = "5/0/0", objType = "item", count = 1, seconds = 5000 },
    { t = 1135, type = "progress", char = "A", level = 20, uiMapId = 1, talents = "5/0/0", objType = "item", count = 1, seconds = 300 },
    { t = 1136, type = "progress", char = "A", level = 20, uiMapId = 1, talents = "5/0/0", objType = "item", count = 4, seconds = 200 },
    { t = 1140, type = "progress", char = "A", level = 20, uiMapId = 1, talents = "5/0/0", objType = "item", count = 1 },
    { t = 1145, type = "progress", char = "B", level = 20, uiMapId = 7, talents = "1/0/0", objType = "monster", count = 1, seconds = 90, class = "SHAMAN" },
    { t = 1150, type = "kill", char = "A", level = 20, mobLevel = 22, rank = "elite", killSeconds = 20, cycleSeconds = 45 },
    { t = 1160, type = "kill", char = "A", level = 20, mobLevel = 22, rank = "elite", killSeconds = 20, cycleSeconds = 900 },
    { t = 1170, type = "leg", char = "A", uiMapId = 1, legMin = 4, legActual = 5 },
}
local st = R.FromEvents(ev)
local kill = st.cells["kill:+1:normal"]
ok(kill == nil, "kills without a measured time are left out, never timed by the gap since the last kill")
local d = st.cells["deaths:1:16-20"]
ok(d and d.count == 1 and d.hours > 0, "deaths counted with hours of play")
local obj = st.cells["objective:A:1:16-20:5/0/0:item"]
ok(obj and obj.n == 2 and near(obj.mean, 35), "seconds per objective action, keyed; untimed and over-long ones left out")
local t2, t3, t4 = st.cells["objective2:A:1:16-20"], st.cells["objective3:A:16-20"], st.cells["objective4:?:16-20"]
ok(t2 and t2.n == 2 and t3 and t3.n == 2 and t4 and t4.n == 2, "coarser fallback cells by character, zone and band, by character and band, by class and band")
ok(st.cells["objective3:B:16-20"] and st.cells["objective3:B:16-20"].n == 1 and st.cells["objective4:SHAMAN:16-20"].n == 1,
   "fallback cells keep characters apart and gather a class")
ok(st.cells["objective:monster"] == nil, "a turn-in's share time is not used as objective time")
local elite = st.cells["kill:+2:elite"]
ok(elite and elite.n == 1 and near(elite.mean, 45), "measured kill seconds used; over two minutes left out")
ok(near(st.cells["travel:1"].mean, 1.25), "travel leg folded as actual over routing's minutes")
for _, c in ipairs(R.List(st.cells)) do
    ok(E.Check("RateCell", c), "cell " .. c.key .. " fits RateCell")
end
ok(E.Check("RateTable", { cells = R.List(st.cells) }), "list fits RateTable")

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
