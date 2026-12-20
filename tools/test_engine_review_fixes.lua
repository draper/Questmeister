-- Engine review fixes: objective numbers that skip, follow-up quests sharing a site with the
-- quest they follow, cached bundle labels, guessed objective counts, start-up errors, and
-- StallWatch formatting and quiet time.
-- Usage: lua5.1 tools/<this file> <repo>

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
local E, B, Opt, St = L.Estimate, L.Bundles, L.Optimizer, L.Stall

-- ------------------------------------------------------------------ 1: skipped objective numbers
local w = W.World(2)
local z = W.Zone(w, 1, "Testvale", 0, 0, 18, 22)
local npc = W.Npc(w, z, 0.3, 0.3)
local q13 = W.Quest(w, { level = 20, xp = 1200, giver = npc, objectives = {
    { type = "monster", count = 4, level = 20, site = W.Spot(z, 0.5, 0.5), spawns = 40 },
    { type = "monster", count = 2, level = 20, site = W.Spot(z, 0.7, 0.7), spawns = 40 } } })
q13.objectives[1].n, q13.objectives[2].n = 1, 3
local q2 = W.Quest(w, { level = 20, xp = 1200, giver = npc, objectives = {
    { type = "monster", count = 8, level = 20, site = W.Spot(z, 0.5, 0.5), spawns = 40 } } })
q2.objectives[1].n = 2
local function player(log)
    return { key = "char:1", level = 20, xp = 0, xpMax = E.LEVEL_XP[20], rested = 0, position = W.Spot(z, 0.3, 0.32),
             questLog = log or {}, completed = {}, abandoned = {}, talents = "0/31/20", class = "SHAMAN" }
end
-- Quest log progress: objective 1 done (4/4), objective 2 untouched, objective 3 half (1/2).
local log = { { id = q13.questId, progress = { { have = 4, need = 4, ["in" .. "dex"] = 1 }, { have = 0, need = 9, ["in" .. "dex"] = 2 }, { have = 1, need = 2, ["in" .. "dex"] = 3 } } },
              { id = q2.questId, progress = { { have = 0, need = 3, ["in" .. "dex"] = 1 }, { have = 5, need = 8, ["in" .. "dex"] = 2 } } } }
local ctx = Opt.Context({ player = player(log), facts = { q13, q2 }, candidates = {}, cells = {}, favor = {} })
ok(ctx.progress[q13.questId][3] == 1 and ctx.progress[q13.questId][2] == 0, "progress is keyed by the quest log objective position")
local items = E.Work(q13, ctx)
local byNo = {}
for _, it in ipairs(items) do byNo[it.objNo] = it end
ok(byNo[1] == nil, "objective 1 (4 of 4 done) needs no more work")
ok(byNo[3] and byNo[3].need == 1, "objective 3 reads its own progress (1 of 2 done, 1 left)")
local items2 = E.Work(q2, ctx)
ok(#items2 == 1 and items2[1].objNo == 2 and items2[1].need == 3, "a quest with only objective 2 reads objective 2's progress (5 of 8, 3 left)")

-- Data tier: counts from the quest log land on the objective with the same number.
local Bus = QM.Bus
local rows = { { questID = q13.questId, objectives = { { have = 0, need = 4, ["in" .. "dex"] = 1 }, { have = 0, need = 9, ["in" .. "dex"] = 2 }, { have = 0, need = 2, ["in" .. "dex"] = 3 } } } }
local saved = {}
for _, o in ipairs(q13.objectives) do saved[#saved + 1] = o.count; o.count = nil end
-- Use a real compiled quest with skipped numbers when present, else check the lookup directly.
local D = QM.Data.Port
D.Start({ store = {}, playerApi = { questLog = function() return rows end } })
local got
local tok = Bus.Subscribe("Logic", "QuestFactsLoaded", function(ev) got = ev end)
-- q13 is a test quest unknown to the compiled data; exercise the mapping through LogCounts instead.
local lc = D.LogCounts()
ok(lc[q13.questId] and lc[q13.questId][3] == 2 and lc[q13.questId][2] == 9, "quest log counts are keyed by objective position")
Bus.Unsubscribe(tok)
for i, o in ipairs(q13.objectives) do o.count = saved[i] end

-- ------------------------------------------------------------------ 4: guessed counts give way to real ones
local Own = QM.Data.Own
local real = Own.Facts(7)   -- Kobold Camp Cleanup: "Kill 10 Kobold Vermin"
ok(real and real.objectives and #real.objectives >= 1, "compiled quest 7 loaded")
if real then
    for _, o in ipairs(real.objectives) do o.count, o.countGuessed = nil, nil end
    local logRows = {}
    D.Start({ store = {}, playerApi = { questLog = function() return logRows end } })
    local facts
    local t2 = Bus.Subscribe("Logic", "QuestFactsLoaded", function(ev) facts = ev and ev.facts end)
    Bus.Publish("Logic", "QuestFactsRead", { questIds = { 7 }, requestId = "g1" })
    local o1 = facts and facts[1] and facts[1].objectives[1]
    ok(o1 and o1.count == 10 and o1.countGuessed == true, "count guessed from the quest text (10)")
    logRows = { { questID = 7, objectives = { { have = 0, need = 12, ["in" .. "dex"] = 1 } } } }
    Bus.Publish("Logic", "QuestFactsRead", { questIds = { 7 }, requestId = "g2" })
    o1 = facts and facts[1] and facts[1].objectives[1]
    ok(o1 and o1.count == 12 and not o1.countGuessed, "the real quest log count (12) replaces the guessed count")
    logRows = {}
    Bus.Publish("Logic", "QuestFactsRead", { questIds = { 7 }, requestId = "g3" })
    o1 = facts and facts[1] and facts[1].objectives[1]
    ok(o1 and o1.count == 12, "a later text guess does not replace the real count")
    Bus.Unsubscribe(t2)
    -- Bracketed numbers are not counts.
    local heal = { objectives = { { n = 1 } }, objectiveLines = "Seek Guard Roberts and heal his wounds using Lesser Heal (Rank 2)." }
    ok(D.QuestCounts(5624, heal) == nil, "(Rank 2) is not read as an objective count")
end

-- ------------------------------------------------------------------ 2: follow-up at the same site
local a = W.Quest(w, { level = 20, xp = 1200, giver = npc, objectives = { { type = "monster", count = 10, level = 20, site = W.Spot(z, 0.6, 0.6), spawns = 40 } } })
local b = W.Quest(w, { level = 20, xp = 1200, giver = npc, prereqsAll = { a.questId }, objectives = { { type = "monster", count = 8, level = 20, site = W.Spot(z, 0.605, 0.6), spawns = 40 } } })
local c = W.Quest(w, { level = 20, xp = 1200, giver = npc, prereqsAll = { b.questId }, objectives = { { type = "monster", count = 8, level = 20, site = W.Spot(z, 0.6, 0.602), spawns = 40 } } })
a.unlocks = { b.questId }
local ctx2 = Opt.Context({ player = player(), facts = { a, b, c }, candidates = {}, cells = {}, favor = {} })
local sa, sb, sc = E.Quest(a, ctx2), E.Quest(b, ctx2), E.Quest(c, ctx2)
sa.facts, sb.facts, sc.facts = a, b, c
sb.after, sc.after = { a.questId }, { b.questId }
local pair = B.Score({ sa, sb }, ctx2)
ok(pair.xpPerMin > 0 and #pair.stops > 0, "a follow-up done at its prerequisite's site still forms a bundle")
local sites = 0
for _, st in ipairs(pair.stops) do if st.type == "site" then sites = sites + 1 end end
ok(sites == 2, "the follow-up's site stays its own stop")
local pos = {}
for i, st in ipairs(pair.stops) do
    local k = st.type .. (st.questIds[1] == b.questId and "+" or "")
    pos[k] = pos[k] or i
end
ok(pos["turnin"] and pos["pickup+"] and pos["site+"] and pos["turnin"] < pos["pickup+"] and pos["pickup+"] < pos["site+"],
   "order: first turn-in, then follow-up pickup, then follow-up site")
local trio = B.Score({ sa, sb, sc }, ctx2)
ok(trio.xpPerMin > 0 and #trio.stops > 0, "a three-step chain at one site still forms a bundle")
-- Unrelated quests at the same site still share it.
local d = W.Quest(w, { level = 20, xp = 1200, giver = npc, objectives = { { type = "monster", count = 6, level = 20, site = W.Spot(z, 0.602, 0.6), spawns = 40 } } })
local sd = E.Quest(d, ctx2)
sd.facts = d
local shared = B.Score({ sa, sd }, ctx2)
sites = 0
for _, st in ipairs(shared.stops) do if st.type == "site" then sites = sites + 1 end end
ok(sites == 1, "two unrelated quests at one site still share a stop")
local built = B.Build({ sa, sb }, ctx2)
local both = false
for _, x in ipairs(built) do if #x.questIds == 2 then both = true end end
ok(both, "Build lists the prerequisite and follow-up together")

-- ------------------------------------------------------------------ 3: cached bundle labels
local qs = {}
for i = 1, 6 do
    local fx = 0.2 + i * 0.1
    qs[#qs + 1] = W.Quest(w, { level = 20, xp = 900 + i * 100, giver = W.Npc(w, z, fx, 0.2), objectives = {
        { type = "monster", count = 6 + i, level = 20, site = W.Spot(z, fx, 0.3 + (i % 3) * 0.1), spawns = 40 } } })
end
local facts = { a, b, d }
for _, q in ipairs(qs) do facts[#facts + 1] = q end
local cands = {}
for _, q in ipairs(facts) do cands[#cands + 1] = { questId = q.questId, minutes = 1 } end
local pin = { player = player(), facts = facts, candidates = cands, cells = {}, favor = {}, uiMapId = 1 }
local plan = Opt.Compute(pin)
ok(#plan.bundles > 0, "plan has bundles")
local snap = {}
for i, x in ipairs(plan.bundles) do snap[i] = { ref = x, id = x.id, explore = x.explore, kept = x.kept } end
local ctx3 = Opt.Context(pin)
-- Later passes on the same context reuse cached scores and relabel their own lists.
local scored = {}
for _, f in ipairs(facts) do local s = E.Quest(f, ctx3); s.facts = f; scored[#scored + 1] = s end
B.Build(scored, ctx3)
B.Build({ scored[1], scored[2] }, ctx3)
local ids = {}
for _, x in ipairs(plan.bundles) do ids[#ids + 1] = x.questIds[1] end
Opt.Keep(plan.bundles, scored, { ids[1] }, ctx3)
local same = true
for i, x in ipairs(plan.bundles) do
    local s = snap[i]
    if x ~= s.ref or x.id ~= s.id or x.explore ~= s.explore or x.kept ~= s.kept then same = false end
end
ok(same, "later bundle passes do not relabel the plan's bundles")
local idsOk = true
for i, x in ipairs(plan.bundles) do if x.id ~= "b:" .. i then idsOk = false end end
ok(idsOk, "plan bundle ids stay b:1, b:2, ...")
-- The cache itself carries no plan labels.
local labelled = false
for _, x in pairs(ctx3.scoreCache or {}) do if x.id or x.explore or x.kept then labelled = true end end
local ctxp = nil
ok(not labelled, "cached bundle scores carry no plan labels")

-- ------------------------------------------------------------------ 5: start-up errors
local msgs = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) msgs[#msgs + 1] = m end }
local function boot()
    local chunk = assert(loadfile(REPO .. "/Questmeister/Core/Boot.lua"))
    chunk("Questmeister", QM)
end
local gameStart, optStart = QM.Data.Game and QM.Data.Game.Start, Opt.Start
QM.Data.Game = QM.Data.Game or {}
QM.Data.Game.Start = function() error("data boom") end
Opt.Start = function() error("engine boom") end
boot()
QM.Data.Game.Start, Opt.Start = gameStart, optStart
local dataN, engN = 0, 0
for _, m in ipairs(msgs) do
    if string.match(m, "data boom", 1, true) then dataN = dataN + 1 end
    if string.match(m, "engine boom", 1, true) then engN = engN + 1 end
end
ok(dataN == 1, "a data start-up error is printed once (" .. dataN .. ")")
ok(engN == 1, "an optimizer start-up error is printed once (" .. engN .. ")")
DEFAULT_CHAT_FRAME = nil

-- ------------------------------------------------------------------ 6: Stall
ok(St.Commas(-123) == "-123", "Commas(-123) is -123, got " .. tostring(St.Commas(-123)))
ok(St.Commas(-1234567) == "-1,234,567", "Commas(-1234567) keeps the sign, got " .. tostring(St.Commas(-1234567)))
ok(St.Commas(1234567) == "1,234,567", "Commas(1234567) unchanged")
local function run(wt, from, to, step, xpEach)
    for t = from, to, step do
        St.Tick(wt, t)
        if xpEach and xpEach > 0 then St.Xp(wt, xpEach) end
    end
end
local ws = St.New(L.Rules.Merge())
St.Plan(ws, 200)
run(ws, 0, 21 * 60, 60, 80)
local s1 = St.Check(ws)
ok(s1 and s1.rule == "slow", "slow fires first")
ok(St.Check(ws) == nil, "slow stays quiet right after")
-- Another rule fires a few minutes later.
St.SetDry(ws, true)
local sd
run(ws, 22 * 60, 25 * 60, 60, 400)
sd = St.Check(ws)
ok(sd and sd.rule ~= "slow", "a different rule (" .. tostring(sd and sd.rule) .. ") may fire within 20 minutes")
-- Slow is still inside its own 20 quiet minutes (fired at 21), even after dry fired.
St.SetDry(ws, false)
run(ws, 26 * 60, 30 * 60, 60, 10)
ok(St.Check(ws) == nil, "slow stays quiet within its own 20 minutes")
run(ws, 31 * 60, 42 * 60, 60, 10)
local s2 = St.Check(ws)
ok(s2 and s2.rule == "slow", "slow may fire again after its own 20 quiet minutes (got " .. tostring(s2 and s2.rule) .. ")")

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
