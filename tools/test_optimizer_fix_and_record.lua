-- Tests for optimizer fix-and-record changes (items 1-8).
-- Usage: lua5.1 tools/test_optimizer_fix_and_record.lua [repo]

local REPO = arg[1] or "."
local passed, failed = 0, 0
local function ok(cond, name)
    if cond then passed = passed + 1 io.write("PASS ", name, "\n")
    else failed = failed + 1 io.write("FAIL ", name, "\n") end
end
local function near(a, b, eps)
    return type(a) == "number" and type(b) == "number" and math.abs(a - b) <= (eps or 1e-4)
end

local load = dofile(REPO .. "/tools/layers_load.lua")
local QM = load(REPO)
local Own = QM.Data.Own
local Rates = QM.Data.Rates
local History = QM.Data.History
local Port = QM.Data.Port
local Opt = QM.Logic.Optimizer
local Est = QM.Logic.Estimate
local Learn = QM.Logic.Learn
local Bundles = QM.Logic.Bundles
local Rules = QM.Logic.Rules
local Ent = QM.Entities

-- Item 1: Objective typing tags kill, mob-drop collect, object, use, talk, explore, dungeon.
do
    local t1, m1 = Own.ClassifyObjective("Kill 12 Starving Dire Wolves and 8 Rabid Dire Wolves, then return to Lars.")
    ok(t1 == "monster" and m1 == true, "item 1: kill quest classified as monster with mobDrop")

    local t2, m2 = Own.ClassifyObjective("Bring 15 Centaur Ears to Corporal Melkins at Nijel's Point in Desolace.")
    ok(t2 == "item" and m2 == true, "item 1: mob-drop collect quest classified as item with mobDrop")

    local t3, m3 = Own.ClassifyObjective("Collect 8 Trapped Game from traps found in Sprung Traps in the Barrens.")
    ok(t3 == "object" and m3 == false, "item 1: ground-trap collect classified as object, not mob drop")

    local t4, m4 = Own.ClassifyObjective("Throw the Pouch of Tomb Dust into The Great Sea and return to Caretaker Alaric.")
    ok(t4 == "spell" and m4 == false, "item 1: use/throw objective classified as spell")

    local t5, m5 = Own.ClassifyObjective("Speak with Magistrate Solomon in Lakeshire.")
    ok(t5 == "talk" and m5 == false, "item 1: talk objective classified as talk")

    local t6, m6 = Own.ClassifyObjective("Explore the Ruins of Alterac and report back.")
    ok(t6 == "explore" and m6 == false, "item 1: explore objective classified as explore")

    -- Quest 226 (Wolves at Our Heels): kill quest earns mob XP and kills > 0.
    local f226 = Own.Facts(226)
    ok(f226 and f226.objectives[1] and f226.objectives[1].type == "monster", "item 1: quest 226 decoded as monster")
    ok(f226.objectives[1].mobLevelMin == f226.level and f226.objectives[1].targetIds ~= nil, "item 1: quest 226 has mobLevelMin and targetIds")
    local counts = Port.QuestCounts(226, f226)
    for i, o in ipairs(f226.objectives) do o.count = counts[o.n or i] end
    local ctx = {
        level = 23, xp = 0, xpMax = Est.LEVEL_XP[23], rested = 0,
        position = { uiMapId = 1431, x = 0.08, y = 0.33 }, uiMapId = 1431,
        cells = {}, who = { char = "Test-", class = "HUNTER" }, favor = {}, progress = {},
        inLog = {}, complete = {}, completed = {}, hidden = {}, facts = { [226] = f226 },
        rules = Rules.Merge(), legMinutes = {}, legCache = {},
        travelFactor = function() return 1 end, deathRate = Learn.H0,
    }
    local sc226 = Est.Quest(f226, ctx)
    ok(sc226.xp.mobShare > 0 and sc226.xp.total > sc226.xp.quest, "item 1: quest 226 earns mob XP > 0")
    ok(sc226.items[1].kills == 12 and sc226.items[2].kills == 8, "item 1: quest 226 kills = 12 and 8")

    -- Quest 1387 (Centaur Bounty): mob-drop collect quest earns mob XP.
    local f1387 = Own.Facts(1387)
    ok(f1387 and f1387.objectives[1].type == "item" and f1387.objectives[1].mobLevelMin == f1387.level,
       "item 1: quest 1387 decoded as mob-drop item")
    f1387.objectives[1].count = 15
    ctx.level = 33
    ctx.facts[1387] = f1387
    local sc1387 = Est.Quest(f1387, ctx)
    ok(sc1387.xp.mobShare > 0 and sc1387.items[1].kills > 15, "item 1: quest 1387 earns mob XP with drop rate")
end

-- Item 2: Farming baseline uses full-cycle kill times (including recovery), not bare combat slice.
do
    local evs = {
        { t = 0, type = "login", char = "C", uiMapId = 1443, level = 33 },
        -- Legacy kills with only killSeconds (15s combat), spaced 38s apart (full cycle with recovery).
        { t = 10, type = "kill", char = "C", uiMapId = 1443, level = 33, mobLevel = 32, rank = "normal", killSeconds = 15 },
        { t = 48, type = "kill", char = "C", uiMapId = 1443, level = 33, mobLevel = 32, rank = "normal", killSeconds = 15 },
        { t = 86, type = "kill", char = "C", uiMapId = 1443, level = 33, mobLevel = 32, rank = "normal", killSeconds = 15 },
        { t = 124, type = "kill", char = "C", uiMapId = 1443, level = 33, mobLevel = 32, rank = "normal", killSeconds = 15 },
        { t = 162, type = "kill", char = "C", uiMapId = 1443, level = 33, mobLevel = 32, rank = "normal", killSeconds = 15 },
    }
    local st = Rates.FromEvents(evs)
    local cell = st.cells["kill:-1:normal"]
    ok(cell and cell.n == 4 and near(cell.mean, 38, 1e-3), "item 2: legacy consecutive kills use full 38s cycle, not 15s combat slice")
    local est = Learn.Kill(st.cells, -1, false)
    ok(not est.clamped and est.factor > 0.95 and est.factor < 1.10, "item 2: full-cycle kill cell is unclamped (not pinned at 0.70)")

    -- Explicit cycleSeconds from new Game.lua format takes precedence.
    local st2 = Rates.FromEvents({
        { t = 100, type = "kill", char = "C", uiMapId = 1443, level = 33, mobLevel = 33, rank = "normal", killSeconds = 12, cycleSeconds = 42 },
        { t = 142, type = "kill", char = "C", uiMapId = 1443, level = 33, mobLevel = 33, rank = "normal", killSeconds = 11, cycleSeconds = 42 },
        { t = 184, type = "kill", char = "C", uiMapId = 1443, level = 33, mobLevel = 33, rank = "normal", killSeconds = 13, cycleSeconds = 42 },
    })
    local est2 = Learn.Kill(st2.cells, 0, false)
    ok(est2.n == 3 and not est2.clamped and near(est2.measured, 42, 1e-3), "item 2: explicit cycleSeconds drives unclamped kill cell")

    -- Isolated legacy kill without cycleSeconds does not pollute cell with bare combat slice.
    local st3 = Rates.FromEvents({
        { t = 10, type = "kill", char = "C", uiMapId = 1443, level = 33, mobLevel = 33, rank = "normal", killSeconds = 10 },
    })
    ok(st3.cells["kill:+0:normal"] == nil, "item 2: isolated combat-only killSeconds is not fed into full-cycle cell")
end

-- Item 3: Route open objectives before turn-in even when objective counts are missing.
do
    local f335 = Own.Facts(335) -- A Noble Brew: 2 objectives with locations, no numeric counts in text
    ok(f335 and #f335.objectives == 2, "item 3: quest 335 has 2 objectives with locations")
    local ctx = {
        level = 33, xp = 0, xpMax = Est.LEVEL_XP[33], rested = 0,
        position = { uiMapId = 1453, x = 0.62, y = 0.74 }, uiMapId = 1453,
        cells = {}, who = { char = "Test-", class = "WARRIOR" }, favor = {},
        progress = { [335] = { [1] = 1, [2] = 0 } },
        inLog = { [335] = true }, complete = {}, completed = {}, hidden = {},
        facts = { [335] = f335 }, rules = Rules.Merge(), legMinutes = {}, legCache = {},
        travelFactor = function() return 1 end, deathRate = Learn.H0,
    }
    local sc = Est.Quest(f335, ctx)
    sc.facts = f335
    ok(type(sc.openSites) == "table" and #sc.openSites == 2, "item 3: openSites populated for missing-count open objectives")
    local b = Bundles.Score({ sc }, ctx)
    local firstSite, turnIdx
    for i, st in ipairs(b.stops) do
        if st.type == "site" and not firstSite then firstSite = i end
        if st.type == "turnin" then turnIdx = i end
    end
    ok(firstSite ~= nil and turnIdx ~= nil and firstSite < turnIdx, "item 3: bundle routes open objective site before turn-in")
end

-- Item 4: Razorfen Kraul quest 96264 tagged as dungeon and excluded by default dungeon rule.
do
    local f96264 = Own.Facts(96264)
    ok(f96264 and f96264.tag == "dungeon", "item 4: quest 96264 has tag == dungeon")
    ok(f96264.objectives[1] and f96264.objectives[1].dungeon == true, "item 4: quest 96264 objective marked dungeon")
    ok(Rules.IsDungeon(f96264) == true, "item 4: Rules.IsDungeon(96264) is true")
    local allow, why = Rules.Check(f96264, { level = 33, completed = {}, inLog = { [96264] = true } }, Rules.defaults)
    ok(not allow and why == "dungeon", "item 4: default dungeon rule excludes 96264 even when in log")
end

-- Item 5: Desolace deaths deduplicated (one death per revive).
do
    local evs = {
        { t = 0, type = "login", char = "Smelly-", uiMapId = 1443, level = 33 },
        { t = 100, type = "death", char = "Smelly-", uiMapId = 1443, level = 33 },
        { t = 101, type = "death", char = "Smelly-", uiMapId = 1443, level = 33 },
        { t = 200, type = "revive", char = "Smelly-", uiMapId = 1443, level = 33, activeSeconds = 100 },
        { t = 300, type = "death", char = "Smelly-", uiMapId = 1443, level = 33 },
        { t = 301, type = "death", char = "Smelly-", uiMapId = 1443, level = 33 },
        { t = 400, type = "revive", char = "Smelly-", uiMapId = 1443, level = 33, activeSeconds = 100 },
    }
    local st = Rates.FromEvents(evs)
    local d = st.cells["deaths:1443:31-35"]
    ok(d and d.count == 2, "item 5: duplicate deaths before revive count once per revive (got " .. tostring(d and d.count) .. ")")
end

-- Item 6: Twinmap XP/min and in-game optimizer XP/min come from one source (Opt.QuestRate).
do
    local f226 = Own.Facts(226)
    local counts = Port.QuestCounts(226, f226)
    for i, o in ipairs(f226.objectives) do o.count = counts[o.n or i] end
    local input = {
        player = { key = "Test-", level = 23, xp = 0, xpMax = Est.LEVEL_XP[23], rested = 0,
                   position = { uiMapId = 1431, x = 0.08, y = 0.33 }, questLog = {},
                   completed = {}, abandoned = {}, class = "HUNTER", faction = "A", race = "Human" },
        facts = { f226 },
        candidates = { { questId = 226, minutes = 3.5 } },
        cells = {}, favor = {}, uiMapId = 1431,
    }
    local plan = Opt.Compute(input)
    local optScore = plan.scores[226]
    local rate, sc = Opt.QuestRate(226, 3.5, f226)
    ok(optScore and rate and near(rate, optScore.xpPerMin, 1e-6), "item 6: Opt.QuestRate matches optimizer plan.scores exactly")
    -- Even when quest is not in lastPlan.scores, Opt.QuestRate uses lastCtx (same cells, rested, favor).
    plan.scores[226] = nil
    local rate2 = Opt.QuestRate(226, 3.5, f226)
    ok(rate2 and near(rate2, optScore.xpPerMin, 1e-6), "item 6: Opt.QuestRate fallback under lastCtx matches plan score exactly")
end

-- Item 7: Automatic logging of plan, xp, loot, complete, movement form (entities + History.TYPES).
do
    local samples = {
        { t = 10, type = "plan", char = "A", pick = { 226 }, xp = 3410, mobXp = 2160, minutes = 17.6,
          travelMin = 4.9, objMin = 10.8, stopsMin = 2.1, riskMin = 0.09, baseline = 176 },
        { t = 20, type = "xp", char = "A", amount = 250, source = "explore", uiMapId = 1431 },
        { t = 30, type = "loot", char = "A", seconds = 1.45, uiMapId = 1431 },
        { t = 40, type = "pos", char = "A", uiMapId = 1431, x = 0.12, y = 0.30, form = "mount" },
        { t = 50, type = "complete", char = "A", questId = 226, loggedInSeconds = 420.5, uiMapId = 1431 },
        { t = 60, type = "turnin", char = "A", questId = 226, xp = 1250, loggedInSeconds = 480.25 },
    }
    local store = History.Attach({})
    for _, ev in ipairs(samples) do
        local good, err = Ent.Check("SessionEvent", ev)
        ok(good, "item 7: SessionEvent schema accepts " .. ev.type .. (err and (" (" .. err .. ")") or ""))
        ok(History.Record(store, ev, Rates), "item 7: History.Record stores " .. ev.type)
    end
    -- Audit.TurnIn prefers loggedInSeconds over wall clock.
    local a = QM.Logic.Audit.New()
    QM.Logic.Audit.Accept(a, "A", 226, 1000)
    -- Wall clock is 100000s (~1667 min offline), loggedInSeconds is 600s (10 min).
    local row = QM.Logic.Audit.TurnIn(a, "A", 226, 101000, 1250, true, 600)
    ok(near(row.minutes, 10, 1e-4) and near(row.wallMinutes, 100000 / 60, 1e-2),
       "item 7: Audit.TurnIn uses logged-in minutes without offline time")
end

-- Item 8: Rolling/compacted play log preserves rate cells across cap rollover & migrates v1 losslessly.
do
    -- v1 migration keeps every existing event and initializes archivedCells.
    local v1 = { version = 1, events = { { t = 1, type = "login", char = "A" } }, abandoned = { A = { 99 } }, completed = { A = { 1, 2 } } }
    local migrated = History.Attach(v1)
    ok(migrated.version == 2 and #migrated.events == 1 and type(migrated.archivedCells) == "table"
       and migrated.abandoned.A[1] == 99 and #migrated.completed.A == 2,
       "item 8: v1 store migrates to v2 without losing events, abandoned or completed")

    -- Rolling compaction: verify that folding N events directly vs compacting mid-stream yields identical RateCells!
    local all = { { t = 0, type = "login", char = "A", uiMapId = 1443, level = 33 } }
    for i = 1, 30 do
        all[#all + 1] = { t = i * 40, type = "kill", char = "A", uiMapId = 1443, level = 33, mobLevel = 32,
                          rank = "normal", killSeconds = 15, cycleSeconds = 35 + (i % 5) }
    end
    local direct = Rates.FromEvents(all)

    local origCap = History.EVENT_CAP
    History.EVENT_CAP = 20
    local rolling = History.Attach({})
    for _, ev in ipairs(all) do History.Record(rolling, ev, Rates) end
    History.EVENT_CAP = origCap

    ok(#rolling.events <= 20 and rolling.archivedCount > 0, "item 8: rolling store stays bounded at <= EVENT_CAP")
    local rebuilt = Rates.FromEvents(rolling.events, rolling.archivedCells, rolling.compactCarry)
    local cDir = direct.cells["kill:-1:normal"]
    local cReb = rebuilt.cells["kill:-1:normal"]
    ok(cDir and cReb and cDir.n == cReb.n and near(cDir.mean, cReb.mean, 1e-6) and near(cDir.m2, cReb.m2, 1e-4),
       "item 8: compacted + rolling events rebuild exact same Welford RateCell (n=" .. tostring(cReb and cReb.n) .. ")")
    local dDir = direct.cells["deaths:1443:31-35"]
    local dReb = rebuilt.cells["deaths:1443:31-35"]
    ok(dDir and dReb and dDir.count == dReb.count and near(dDir.hours, dReb.hours, 1e-6),
       "item 8: compacted + rolling events preserve exact death hours across boundary")
end

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
