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


-- ------------------------------------------------------------------ PR #38 review items (1-11)

-- Item 1: 75 s kill-cycle cap + chain break at turnin, accept, vendor
do
    local st = QM.Data.Rates.FromEvents({
        { type = "kill", t = 100, char = "A", uiMapId = 1431, level = 23, mobLevel = 22, rank = "normal", killSeconds = 12 },
        { type = "kill", t = 210, char = "A", uiMapId = 1431, level = 23, mobLevel = 22, rank = "normal", killSeconds = 14 },
        { type = "turnin", t = 220, char = "A", uiMapId = 1431, level = 23, questId = 226 },
        { type = "kill", t = 250, char = "A", uiMapId = 1431, level = 23, mobLevel = 22, rank = "normal", killSeconds = 11 },
        { type = "accept", t = 260, char = "A", uiMapId = 1431, level = 23, questId = 227 },
        { type = "kill", t = 290, char = "A", uiMapId = 1431, level = 23, mobLevel = 22, rank = "normal", killSeconds = 11 },
        { type = "vendor", t = 300, char = "A", uiMapId = 1431, level = 23 },
        { type = "kill", t = 330, char = "A", uiMapId = 1431, level = 23, mobLevel = 22, rank = "normal", killSeconds = 11 },
        { type = "kill", t = 365, char = "A", uiMapId = 1431, level = 23, mobLevel = 22, rank = "normal", killSeconds = 12 },
    })
    local c = st.cells["kill:-1:normal"]
    ok(c and c.n == 2 and math.abs(c.mean - 55) < 0.01,
        "item 1: 110 s kill cycle capped at 75 s and chains split at turnin/accept/vendor (n="
        .. tostring(c and c.n) .. ", mean=" .. tostring(c and c.mean) .. ")")
end

-- Item 2: FarmRate uses the same full-cycle kill time with or without samples
do
    local E = QM.Logic.Estimate
    local filledCells = { ["kill:-1:normal"] = { key = "kill:-1:normal", n = 20, mean = 36.8, m2 = 100 } }
    local rFilled, kFilled = E.FarmRate(22, false, { level = 23, cells = filledCells, rested = 0 })
    local rModel, kModel = E.FarmRate(22, false, { level = 23, cells = {}, rested = 0 })
    local per = E.MobXp(22, 23, false)
    local waitDiv = 1 - E.WAIT_SHARE
    ok(kFilled.tier ~= "T5" and math.abs(rFilled - per / (kFilled.value / waitDiv) * 60) < 0.01,
        "item 2/4: filled FarmRate uses the shrunk Learn.Kill value with WAIT_SHARE when no character calibration passes and no double-counted search")
    local baseModel = QM.Logic.Learn.ModelKillSeconds(-1, false)
    ok(kModel.tier == "T5" and math.abs(rModel - per / (baseModel / waitDiv) * 60) < 0.01,
        "item 2/4: unfilled T5 FarmRate uses the full-cycle model prior with WAIT_SHARE when no character calibration passes")
    local thinCells = { ["kill:+1:normal"] = { key = "kill:+1:normal", n = 6, mean = 25.0, m2 = 30 } }
    local rThin, kThin = E.FarmRate(24, false, { level = 23, cells = thinCells, rested = 0 })
    local perPlus1 = E.MobXp(24, 23, false)
    local Lr = QM.Logic.Learn
    local wThin = 6 / (6 + Lr.KILL_K)
    local expectThin = (wThin * 25.0 + (1 - wThin) * kThin.model)
    ok(kThin.n == 6 and math.abs(kThin.value - expectThin) < 0.01
       and math.abs(rThin - perPlus1 / (kThin.value / waitDiv) * 60) < 0.01,
        "one kill-speed source: thin cell (n=6) shrinks toward the model by n/(n+k) in FarmRate")
end

-- Item 3: Estimate.Work uses Learn.Kill as single kill-speed source (matching FarmRate)
do
    local E = QM.Logic.Estimate
    local filledCells = { ["kill:-1:normal"] = { key = "kill:-1:normal", n = 20, mean = 36.8, m2 = 100 } }
    local f = {
        questId = 99901, name = "Kill Test", level = 22, xp = 1000,
        objectives = { { n = 1, type = "monster", count = 10, mobLevelMin = 22, mobLevelMax = 22,
                         locations = { { uiMapId = 1431, x = 0.5, y = 0.5 } } } },
    }
    local items = E.Work(f, { level = 23, cells = filledCells, who = { char = "A", talents = "0/0/0", class = "HUNTER" }, uiMapId = 1431 })
    ok(#items == 1 and items[1].rate.key == "kill:-1:normal" and items[1].rate.tier == "T3",
        "item 3: Estimate.Work times monster objectives from Learn.Kill")
end

-- Item 4 & Item 8: Per-objective classification + item-only mob-drop matching + "take down"
do
    local Own = QM.Data.Own
    local q216 = Own.Facts(216)
    ok(q216 and q216.objectives[1] and q216.objectives[1].type == "monster",
        "item 8: quest 216 ('Take down') classified as monster")
    local q335 = Own.Facts(335)
    ok(q335 and q335.objectives[1] and not q335.objectives[1].mobDrop,
        "item 8: quest 335 ('Black Claw' giver) not marked as mob drop")
    local q38 = Own.Facts(38)
    ok(q38 and #q38.objectives == 4 and q38.objectives[1].mobDrop and q38.objectives[2].mobDrop
       and q38.objectives[3].mobDrop and not q38.objectives[4].mobDrop,
        "item 4: quest 38 marks meat/snouts/eyes as mob drops and leaves Okra non-mob")
    local q780 = Own.Facts(780)
    ok(q780 and #q780.objectives == 2 and q780.objectives[1].type == "item" and q780.objectives[1].mobDrop
       and q780.objectives[2].type == "item" and q780.objectives[2].mobDrop,
        "item 4: quest 780 tags both collect objectives as mob-drop items, not monster")
    local q358 = Own.Facts(358)
    ok(q358 and #q358.objectives == 3 and q358.objectives[1].type == "monster"
       and q358.objectives[2].type == "monster" and q358.objectives[3].type == "item" and q358.objectives[3].mobDrop,
        "item 4: quest 358 separates 2 monster kill objectives from 1 mob-drop collect objective")
end

-- Item 5: loot SessionEvent accepts quest item ids
do
    local okEv, errEv = Ent.Check("SessionEvent", {
        type = "loot", t = 500, char = "A", uiMapId = 1431, seconds = 0.8, items = { 1015, 2296 },
    })
    ok(okEv, "item 5: loot SessionEvent accepts quest item ids: " .. tostring(errEv))
end

-- Item 6: Kill ledger merges synthetic targets at same site + level + area within a quest and across a bundle
do
    local E, B = QM.Logic.Estimate, QM.Logic.Bundles
    local site = { uiMapId = 1420, x = 0.50, y = 0.50 }
    local fMixed = {
        questId = 99902, name = "Mixed Same Mobs", level = 10, xp = 800,
        giver = { uiMapId = 1420, x = 0.45, y = 0.45 },
        turnIn = { uiMapId = 1420, x = 0.45, y = 0.45 },
        objectives = {
            { n = 1, type = "monster", count = 8, mobLevelMin = 10, mobLevelMax = 10, targetIds = { "q99902:1" }, targetName = "rot hide gnoll", locations = { site } },
            { n = 2, type = "item", mobDrop = true, count = 4, mobLevelMin = 10, mobLevelMax = 10, targetIds = { "q99902:2" }, targetName = "rot hide gnoll", locations = { site } },
        },
    }
    local sc = E.Quest(fMixed, { level = 10, position = fMixed.giver, cells = {}, rested = 0 })
    local expectedMobXp = 16 * E.MobXp(10, 10, false)
    ok(math.abs(sc.xp.mobShare - expectedMobXp) < 0.01,
        "item 6: within-quest ledger uses max(8, 16)=16 kills, not 24 (mobXp=" .. tostring(sc.xp.mobShare) .. ")")
    local fOther = {
        questId = 99903, name = "Overlap Quest", level = 10, xp = 800,
        giver = fMixed.giver, turnIn = fMixed.turnIn,
        objectives = {
            { n = 1, type = "monster", count = 10, mobLevelMin = 10, mobLevelMax = 10, targetIds = { "q99903:1" }, targetName = "rot hide gnoll", locations = { { uiMapId = 1420, x = 0.51, y = 0.50 } } },
        },
    }
    local sc2 = E.Quest(fOther, { level = 10, position = fMixed.giver, cells = {}, rested = 0 })
    sc.facts, sc2.facts = fMixed, fOther
    local bun = B.ScoreSet({ sc, sc2 }, { level = 10, position = fMixed.giver, cells = {}, rested = 0 })
    ok(math.abs(bun.breakdown.mobXp - expectedMobXp) < 0.01,
        "item 6: cross-quest bundle ledger merges overlapping synthetic targets (mobXp=" .. tostring(bun.breakdown.mobXp) .. ")")
end

-- Item 7: Mob level defaulting to quest level is flagged as a guess
do
    local q226 = QM.Data.Own.Facts(226)
    ok(q226 and q226.objectives[1] and q226.objectives[1].mobLevelGuessed == true,
        "item 7: quest 226 marks mobLevelGuessed when defaulting to quest level")
    local fCopy = {}
    for k, v in pairs(q226) do fCopy[k] = v end
    fCopy.objectives = {
        { n = 1, type = "monster", count = 12, mobLevelMin = 21, mobLevelMax = 21, mobLevelGuessed = true,
          locations = q226.objectives[1].locations },
    }
    local items = QM.Logic.Estimate.Work(fCopy, { level = 23, cells = {} })
    local hasGuess = false
    for _, g in ipairs(items[1] and items[1].guess or {}) do
        if g == "quest-level mob" then hasGuess = true end
    end
    ok(hasGuess, "item 7: Estimate.Work flags 'quest-level mob' in item.guess")
end

-- Item 9: Cap archived n at 200 and trim in Compact only after a successful fold
do
    local R, H = QM.Data.Rates, QM.Data.History
    local c = { key = "kill:+0:normal", n = 400, mean = 38.0, m2 = 400 * 25 }
    R.CapCell(c, 200)
    ok(c.n == 200 and math.abs(c.mean - 38.0) < 1e-6 and math.abs(c.m2 - 200 * 25) < 1e-6,
        "item 9: CapCell caps n at 200 while preserving mean and variance")
    local store = H.Attach({ events = {
        { type = "kill", t = 10, char = "A", uiMapId = 1431, level = 23, mobLevel = 22, rank = "normal", cycleSeconds = 35 },
        { type = "kill", t = 50, char = "A", uiMapId = 1431, level = 23, mobLevel = 22, rank = "normal", cycleSeconds = 37 },
    } })
    local dropped = H.Compact(store, 1, { bad = true })
    ok(dropped == 0 and #store.events == 2,
        "item 9: Compact refuses to trim when rates module is invalid")
end

-- Item 10: formulaOnly path keeps open-site travel legs (quests 335 and 691)
do
    local E, Own = QM.Logic.Estimate, QM.Data.Own
    local q335 = Own.Facts(335)
    local sc335 = E.Quest(q335, { level = 40, position = q335.giver, cells = {}, rested = 0, legMinutes = { [335] = 0 } })
    ok(sc335.minutes.travelShare > 0.5,
        "item 10: quest 335 formulaOnly score keeps open-site travel legs (travel=" .. string.format("%.2f", sc335.minutes.travelShare) .. " min)")
    local q691 = Own.Facts(691)
    local sc691 = E.Quest(q691, { level = 35, position = q691.giver, cells = {}, rested = 0, legMinutes = { [691] = 0 } })
    ok(sc691.minutes.travelShare > 0.5,
        "item 10: quest 691 formulaOnly score keeps open-site travel legs (travel=" .. string.format("%.2f", sc691.minutes.travelShare) .. " min)")
end

-- Item 11: TwinmapBridge.xpPerMin agrees with in-game optimizer for an in-log quest AND a not-in-log quest with a long leg
do
    _G.Questmeister = _G.Questmeister or {}
    _G.TwinmapAPI = { v1 = { Register = function() return { SetRoute = function() end, ClearRoute = function() end, SetPin = function() end, ClearPin = function() end } end } }
    _G.CreateFrame = function() return { SetScript = function() end, RegisterEvent = function() end } end
    _G.UnitLevel = function() return 23 end
    _G.GetXPExhaustion = function() return 0 end
    _G.GetNumQuestLogEntries = function() return 0, 0 end
    _G.C_QuestLog = _G.C_QuestLog or { GetQuestObjectives = function() return nil end }
    local bridgeChunk = assert(loadfile("Questmeister/TwinmapBridge.lua"))
    bridgeChunk("Questmeister", QM)
    local Bridge = QM.TwinmapBridge
    local Opt = QM.Logic.Optimizer
    local Own = QM.Data.Own

    local qInLog = Own.Facts(226)
    local qFar = Own.Facts(245)
    for _, f in ipairs({ qInLog, qFar }) do
        local counts = Port.QuestCounts(f.questId, f)
        for i, o in ipairs(f.objectives) do o.count = counts[o.n or i] end
    end
    local pos = qInLog.giver
    local plan = Opt.Compute({
        player = {
            key = "Test-Realm", level = 23, xp = 0, xpMax = 30000, rested = 0,
            position = pos, zone = "Duskwood",
            questLog = { { id = 226, complete = false, progress = { { have = 4, need = 12 }, { have = 2, need = 8 } } } }, faction = "A", race = "Human",
            completed = {}, abandoned = {}, talents = "0/0/0", class = "HUNTER",
        },
        candidates = { { questId = 245, minutes = 15.0 } },
        facts = { qInLog, qFar },
        cells = {},
        favor = {},
        favorActive = false,
    })
    Opt.lastPlan = plan
    Opt.lastCtx = plan.ctx
    local bridgeInLog = Bridge.xpPerMin(226, qInLog.xp, 0)
    local optInLog = plan.scores[226].xpPerMin
    ok(bridgeInLog and math.abs(bridgeInLog - optInLog) < 0.01,
        string.format("item 11: Twinmap agrees with optimizer for in-log quest 226 (bridge=%.2f, opt=%.2f)", bridgeInLog or -1, optInLog))

    local bridgeFar = Bridge.xpPerMin(245, qFar.xp, 15.0)
    local optFar = plan.scores[245].xpPerMin
    ok(bridgeFar and math.abs(bridgeFar - optFar) < 0.01,
        string.format("item 11: Twinmap agrees with optimizer for not-in-log quest 245 with 15 min leg (bridge=%.2f, opt=%.2f)", bridgeFar or -1, optFar))
end


-- Polish checks: Q226 distinct wolf targetNames, zero-value bundle guard, pet kill event, v1 reader compat
do
    local Own, E, B, R = QM.Data.Own, QM.Logic.Estimate, QM.Logic.Bundles, QM.Data.Rates
    local f226 = Own.Facts(226)
    ok(f226.objectives[1].targetName == "starving dire wolf" and f226.objectives[2].targetName == "rabid dire wolf",
        "polish 2: quest 226 extracts distinct normalized wolf names (" .. tostring(f226.objectives[1].targetName)
        .. " vs " .. tostring(f226.objectives[2].targetName) .. ")")
    local counts = Port.QuestCounts(226, f226)
    for i, o in ipairs(f226.objectives) do o.count = counts[o.n or i] end
    local sc226 = E.Quest(f226, { level = 23, position = f226.giver, cells = {}, rested = 0 })
    ok(math.abs(sc226.xp.mobShare - 2160) < 0.01,
        "polish 2: quest 226 counts both wolf sets (mobXp=" .. tostring(sc226.xp.mobShare) .. ")")

    -- Zero-value quest (no XP, no objectives, no chain) must not pad a bundle
    local spot = { uiMapId = 1443, x = 0.5, y = 0.5 }
    local qGood = { questId = 99910, name = "Good", level = 33, xp = 3000, giver = spot, turnIn = spot, objectives = {} }
    local qEmpty = { questId = 99911, name = "Empty", level = 33, xp = 0, objectives = {} }
    local ctx = { level = 33, position = spot, cells = {}, rested = 0, baseline = 0, scoreCache = {}, legCache = {}, chainCache = {} }
    local sGood, sEmpty = E.Quest(qGood, ctx), E.Quest(qEmpty, ctx)
    sGood.facts, sEmpty.facts = qGood, qEmpty
    local built = B.Build({ sGood, sEmpty }, ctx)
    ok(#built == 1 and #built[1].members == 1 and built[1].members[1].questId == 99910,
        "polish 4a: zero-value quest with no chain does not pad or seed bundles")

    -- Pet kill SessionEvent schema + kill-cycle cell feeding
    local okPet, errPet = Ent.Check("SessionEvent", {
        type = "kill", t = 1000, char = "Smelly-", uiMapId = 1443, level = 33, mobLevel = 32,
        rank = "normal", cycleSeconds = 31.5, pet = true,
    })
    ok(okPet, "polish 3: pet kill SessionEvent passes schema validation: " .. tostring(errPet))
    local stPet = R.FromEvents({
        { type = "kill", t = 1000, char = "Smelly-", uiMapId = 1443, level = 33, mobLevel = 32, rank = "normal", killSeconds = 12, pet = true },
        { type = "kill", t = 1032, char = "Smelly-", uiMapId = 1443, level = 33, mobLevel = 32, rank = "normal", cycleSeconds = 32, pet = true },
    })
    local cp = stPet.cells["kill:-1:normal"]
    ok(cp and cp.n == 1 and math.abs(cp.mean - 32) < 0.01, "polish 3: pet killing blows feed full-cycle kill cells")

    -- v1 events without new v2 fields read cleanly by Rates.FromEvents
    local stV1 = R.FromEvents({
        { type = "kill", t = 100, char = "A", uiMapId = 1431, level = 23, mobLevel = 22, rank = "normal", killSeconds = 15 },
        { type = "kill", t = 138, char = "A", uiMapId = 1431, level = 23, mobLevel = 22, rank = "normal", killSeconds = 14 },
        { type = "pos", t = 145, char = "A", uiMapId = 1431, x = 0.5, y = 0.5 },
        { type = "turnin", t = 150, char = "A", uiMapId = 1431, level = 23, questId = 226 },
    })
    ok(stV1.cells["kill:-1:normal"] and stV1.cells["kill:-1:normal"].n == 1,
        "polish 4b: v2 Rates.FromEvents reads legacy v1 events cleanly without rewriting")
end

-- Recheck 1: Pure kill quests without a real collect verb stay monster (spot checks + full-DB invariant)
do
    local Own = QM.Data.Own
    local pureKillIds = { 9, 12, 13, 14, 56, 57, 170, 185, 186, 187, 190, 191, 192, 194, 195, 196 }
    local bad = {}
    for _, qid in ipairs(pureKillIds) do
        local f = Own.Facts(qid)
        for _, o in ipairs(f and f.objectives or {}) do
            if o.type ~= "monster" then bad[#bad + 1] = qid break end
        end
    end
    ok(#bad == 0, "recheck 1: pure kill quests (9, 12-14, 56-57, 170, 185-187, 190-192, 194-196) stay monster (bad=" .. table.concat(bad, ",") .. ")")

    -- Full-DB invariant: any quest whose objective text has a kill verb and no real collect verb stays monster
    local strongCollect = { "bring ", "collect ", "gather ", "obtain ", "retrieve ", "recover ", "loot ", "fetch ", "acquire ", "steal ", "salvage ", "plunder " }
    local killVerbs = { "kill", "slay", "defeat", "destroy", "eliminate", "execute", "exterminate", "hunt", "dispatch", "cull", "eradicate", "purge" }
    local function hasAny(s, list, isPrefix)
        for _, w in ipairs(list) do
            if isPrefix then
                local p = s:find(w, 1, true)
                if p and s:sub(p - 1, p - 1):match("[%s%p]") and not (w == "bring " and s:sub(p, p + 11) == "bring forth ") then return true end
            else
                if s:find("[^%a]" .. w .. "[^%a]") then return true end
            end
        end
        return false
    end
    local bestTbl, bestN = nil, 0
    for _, v in pairs(QM.Data.Gen) do
        if type(v) == "table" then
            local n = 0; for _ in pairs(v) do n = n + 1 end
            if n > bestN and v[9] then bestN, bestTbl = n, v end
        end
    end
    local flipped = {}
    for id in pairs(bestTbl) do
        if type(id) == "number" then
            local f = Own.Facts(id)
            local txt = f and f.objectiveLines
            if type(txt) == "string" and txt ~= "" and #(f.objectives or {}) > 0 then
                local lo = " " .. string.lower(txt) .. " "
                if hasAny(lo, killVerbs, false) and not hasAny(lo, strongCollect, true)
                   and not lo:find("destroy") and not lo:find("use ") and not lo:find("cast ") then
                    for _, o in ipairs(f.objectives) do
                        if o.type == "item" then flipped[#flipped + 1] = id break end
                    end
                end
            end
        end
    end
    ok(#flipped == 0, "recheck 1: no pure-kill quest without a real collect verb is typed item (flipped=" .. tostring(#flipped) .. ")")
end

-- Recheck 3: Chain exemption applies ONLY when prerequisite is in bundle, dXp > 0, and bundle >= baseline
do
    local B, E = QM.Logic.Bundles, QM.Logic.Estimate
    local pos = { uiMapId = 1420, x = 0.5, y = 0.5 }
    local fSeed = {
        questId = 99910, name = "Fast Seed", level = 20, xp = 2400,
        giver = pos, turnIn = pos,
        objectives = { { n = 1, type = "monster", count = 4, mobLevelMin = 20, mobLevelMax = 20, locations = { pos } } },
    }
    local fUnrelatedAfter = {
        questId = 99911, name = "Weak Unrelated Followup", level = 20, xp = 400,
        giver = pos, turnIn = pos,
        objectives = { { n = 1, type = "monster", count = 12, mobLevelMin = 19, mobLevelMax = 19, locations = { { uiMapId = 1420, x = 0.8, y = 0.8 } } } },
    }
    local ctx = { level = 20, position = pos, cells = {}, rested = 0, baseline = 50, rules = { horizonMin = 60 } }
    local sSeed = E.Quest(fSeed, ctx); sSeed.facts = fSeed
    local sWeak = E.Quest(fUnrelatedAfter, ctx); sWeak.facts = fUnrelatedAfter; sWeak.after = { 88888 }
    local built = B.Build({ sSeed, sWeak }, ctx)
    ok(built[1] and #built[1].questIds == 1 and built[1].questIds[1] == 99910,
        "recheck 3: weak candidate with unrelated after list is not exempted from GROW=1.0")
end

-- Tess C: History.Compact guards corrupt non-table compactCarry.lastT = 0
do
    local R, H = QM.Data.Rates, QM.Data.History
    local store = H.Attach({
        events = {
            { type = "kill", t = 10, char = "A", uiMapId = 1431, level = 23, mobLevel = 22, rank = "normal", cycleSeconds = 35 },
            { type = "kill", t = 50, char = "A", uiMapId = 1431, level = 23, mobLevel = 22, rank = "normal", cycleSeconds = 37 },
        },
        compactCarry = { lastT = 0, lastKill = "bad", lastKillMap = 1, where = 2, dead = false },
    })
    local dropped = H.Compact(store, 1, R)
    ok(dropped == 1 and #store.events == 1,
        "tess C: History.Compact succeeds when compactCarry subfields are corrupt non-tables")
end

-- Tess A: Twinmap pickup path parity (not-in-log quest 226 with minutes = nil, 4.6, or 21)
do
    local Opt = QM.Logic.Optimizer
    local Own = QM.Data.Own
    local q226 = Own.Facts(226)
    local pos = { uiMapId = 1453, x = 0.616, y = 0.760 }
    local plan = Opt.Compute({
        player = { key = "Prissy-", level = 23, xp = 0, xpMax = 25500, rested = 0, position = pos,
                   questLog = {}, completed = {}, abandoned = {}, class = "MAGE", faction = "A", race = "Skyborne", at = 0 },
        facts = { q226 }, candidates = { { questId = 226, minutes = 4.6 } }, cells = {}, favor = {}, uiMapId = 1453,
    })
    local optRate = plan.scores[226] and plan.scores[226].xpPerMin
    local rNil = Opt.QuestRate(226, nil, q226)
    local rLeg = Opt.QuestRate(226, 4.6, q226)
    local rFull = Opt.QuestRate(226, 21, q226)
    ok(optRate and optRate > 0 and math.abs(rNil - optRate) < 1e-6 and math.abs(rLeg - optRate) < 1e-6 and math.abs(rFull - optRate) < 1e-6,
        "tess A: Opt.QuestRate pickup parity matches plan.scores[226] regardless of minutes arg")
end

-- Classifier: named-mob trophies, incidental bring clauses, and "within the" word boundary
do
    local Own = QM.Data.Own
    local function sig(id)
        local f = Own.Facts(id)
        local t = {}
        for _, o in ipairs(f and f.objectives or {}) do
            t[#t + 1] = o.type .. (o.mobDrop and "+m" or "") .. (o.dropRate and ("@" .. tostring(o.dropRate)) or "")
        end
        return table.concat(t, ",")
    end
    ok(sig(6) == "item+m@1" and sig(176) == "item+m@1" and sig(166) == "item+m@1",
        "trophy: unique named-mob trophies 6, 176, 166 are mob drops with drop rate 1 (" .. sig(6) .. ", " .. sig(176) .. ", " .. sig(166) .. ")")
    ok(sig(8501) == "monster", "incidental: 8501 counted kill stays monster despite briefing bring clause (" .. sig(8501) .. ")")
    ok(sig(92470) == "monster,item+m@1", "92470 keeps the counted kill and the trophy drop (" .. sig(92470) .. ")")
    ok(sig(92682):match("monster$") ~= nil and sig(92682):match("^item") ~= nil,
        "92682 keeps gathered apples and the bandit kill (" .. sig(92682) .. ")")
    ok(sig(529) == "monster,monster,object", "529 shipment is not a mob drop and the apprentice kill stays (" .. sig(529) .. ")")
    ok(sig(780) == "item+m,item+m" and sig(757) == "item+m" and sig(358) == "monster,monster,item+m",
        "780, 757, 358 collected drops stay mob-drop items (" .. sig(780) .. " | " .. sig(757) .. " | " .. sig(358) .. ")")
    ok(sig(1301) ~= "monster" and sig(3843) ~= "monster" and not sig(97047):find("monster"),
        "'within the' is not the kill phrase 'thin the' (1301=" .. sig(1301) .. ", 3843=" .. sig(3843) .. ", 97047=" .. sig(97047) .. ")")

    local bad = {}
    local bestTbl, bestN = nil, 0
    for _, v in pairs(QM.Data.Gen) do
        if type(v) == "table" then
            local n = 0; for _ in pairs(v) do n = n + 1 end
            if n > bestN and v[9] then bestN, bestTbl = n, v end
        end
    end
    for id in pairs(bestTbl or {}) do
        if type(id) == "number" then
            local f = Own.Facts(id)
            local txt = f and f.objectiveLines
            if type(txt) == "string" then
                local lo = " " .. string.lower(txt) .. " "
                local countedKill = lo:find("[^%a]kill%s+%d") or lo:find("[^%a]slay%s+%d") or lo:find("[^%a]defeat%s+%d")
                local objs = f.objectives or {}
                if countedKill and #objs == 1 and objs[1].type ~= "monster" and not (objs[1].type == "item" and objs[1].mobDrop) then
                    bad[#bad + 1] = id
                end
            end
        end
    end
    ok(#bad == 0, "whole database: a single counted kill objective is not retyped away from the kill or its collected drop (bad=" .. table.concat(bad, ",") .. ")")
end

-- Corrupt saved rates: garbage compactCarry.where entries and archived cells missing n
do
    local R = QM.Data.Rates
    local evs = {
        { type = "kill", t = 10, char = "A", uiMapId = 1431, level = 23, mobLevel = 22, rank = "normal", cycleSeconds = 35 },
        { type = "pos", t = 20, char = "A", uiMapId = 1431, level = 23 },
    }
    local okWhere, errWhere = pcall(R.FromEvents, evs, {}, { where = { A = 5, B = "x" } })
    ok(okWhere, "corrupt save: non-table compactCarry.where entries are skipped (" .. tostring(errWhere) .. ")")
    local okArch, errArch = pcall(R.FromEvents, evs, { ["kill:-1:normal"] = { key = "kill:-1:normal", mean = 30 } }, nil)
    ok(okArch, "corrupt save: archived cell missing n does not throw (" .. tostring(errArch) .. ")")
    local okBoth, st = pcall(R.FromEvents, evs, { ["kill:-1:normal"] = { key = "kill:-1:normal", mean = 30 } }, { where = { A = "garbage" } })
    ok(okBoth and type(st) == "table", "corrupt save: both bad where and missing n load together")
end

-- Multiple named trophies and remaining corrupt-save cases
do
    local E = QM.Logic.Estimate
    local function work(id, clientCount, progress)
        local f = Own.Facts(id)
        for _, o in ipairs(f.objectives) do
            if clientCount then o.count = clientCount; o.countGuessed = nil end
        end
        return f, E.Work(f, { level = f.level or 20, cells = {}, who = { char = "A" },
                              progress = progress and { [id] = progress } or nil })
    end
    local function summary(f, items)
        local t, kills = {}, 0
        for i, o in ipairs(f.objectives) do
            t[#t + 1] = o.type .. (o.dropRate and ("@" .. tostring(o.dropRate)) or "")
        end
        for _, it in ipairs(items) do kills = kills + (it.kills or 0) end
        return table.concat(t, ","), kills
    end

    local f519, w519 = work(519)
    local s519, k519 = summary(f519, w519)
    ok(s519 == "item@1" and k519 == 3, "519: one bundled trophy objective counts three named kills at drop 1 (" .. s519 .. ", kills=" .. k519 .. ")")
    local _, w519client = work(519, 1)
    ok(w519client[1] and w519client[1].kills == 3, "519: client count of one bundled item still counts three kills")
    local f519one, w519one = work(519, 1, { [1] = 1, [2] = 0, [3] = 0 })
    local _, k519one = summary(f519one, w519one)
    ok(k519one == 2, "519: after 1 of 3 heads in the quest log, 2 kills remain (" .. k519one .. ")")
    local f519second, w519second = work(519, 1, { [1] = 0, [2] = 1, [3] = 0 })
    local _, k519second = summary(f519second, w519second)
    ok(k519second == 2, "519: collecting only the second head also leaves 2 kills (" .. k519second .. ")")
    local f519done, w519done = work(519, 1, { [1] = 1, [2] = 1, [3] = 1 })
    local _, k519done = summary(f519done, w519done)
    ok(k519done == 0 and #w519done == 0, "519: after all 3 heads, 0 kills remain (" .. k519done .. ")")
    local f519bundle, w519bundle = work(519, 3, { [1] = 3 })
    local _, k519bundle = summary(f519bundle, w519bundle)
    ok(k519bundle == 0, "519: completed bundled trophy needs no more kills")

    for _, id in ipairs({ 95427, 95562 }) do
        local f, w = work(id)
        local s, k = summary(f, w)
        ok(s == "item@1,item@1" and #w == 1 and k == 1,
            id .. ": two trophy heads from Chogg'Zac count as one kill (" .. s .. ", kills=" .. k .. ")")
        local f1, w1 = work(id, 1, { [1] = 1, [2] = 0 })
        local _, k1 = summary(f1, w1)
        local f2, w2 = work(id, 1, { [1] = 1, [2] = 1 })
        local _, k2 = summary(f2, w2)
        ok(k1 == 1 and k2 == 0, id .. ": remaining shared kill follows unfinished heads (" .. k1 .. ", " .. k2 .. ")")
    end
    local f879 = Own.Facts(879)
    ok(#f879.objectives == 3 and f879.objectives[1].targetName == "nak" and f879.objectives[2].targetName == "kuz"
       and f879.objectives[3].targetName == "lok orcbane",
        "879: separate trophy objectives map to Nak, Kuz and Lok Orcbane")
    local split = Own.ClassifyObjectives("Kill Targ, Muckrake, and Glommus and bring their heads to Melisara.", "x", nil, 3)
    ok(#split == 3 and split[1].trophyMob == "Targ" and split[2].trophyMob == "Muckrake" and split[3].trophyMob == "Glommus"
       and split[1].dropRate == 1 and split[2].dropRate == 1 and split[3].dropRate == 1,
        "separate head objectives each map to their own named mob at drop 1")
    for _, id in ipairs({ 7636, 97404 }) do
        local f = Own.Facts(id)
        ok(f and #f.objectives == 1 and f.objectives[1].type == "monster", id .. " remains a monster kill objective")
    end
    for _, id in ipairs({ 6, 176, 166 }) do
        local f = Own.Facts(id)
        local o = f and f.objectives[1]
        ok(o and #f.objectives == 1 and o.type == "item" and o.mobDrop and o.dropRate == 1 and not o.trophyKills,
            id .. " remains a single named-mob trophy at drop 1")
    end

    local R, Lr = QM.Data.Rates, QM.Logic.Learn
    local st = R.FromEvents({}, {
        ["kill:+0:normal"] = { n = 5, mean = 40, m2 = 10 },
        ["travel:1429"] = { key = "travel:1429", n = 3, mean = 1, m2 = 0 },
    }, nil)
    local okList, list = pcall(R.List, st.cells)
    ok(okList and #list == 2 and st.cells["kill:+0:normal"].key == "kill:+0:normal"
       and st.cells["kill:+0:normal"].n == 5, "corrupt save: archived cell missing key takes the key it is stored under")

    local progress = {}
    for i = 1, 12 do
        progress[i] = { type = "progress", t = i, char = "X", seconds = 10, count = "2", uiMapId = 1431, level = 23, objType = "object" }
    end
    local okP, stP = pcall(R.FromEvents, progress, {}, nil)
    local foundP = false
    if okP then for _, c in pairs(stP.cells) do if c.mean == 5 then foundP = true end end end
    ok(okP and foundP, "corrupt save: numeric string progress count is read as a number")
    local okBad = pcall(R.FromEvents, { { type = "progress", t = 1, char = "X", seconds = 10, count = "bad" },
                                        { type = "progress", t = 2, char = "X", seconds = 10, count = {} } }, {}, nil)
    ok(okBad, "corrupt save: non-numeric progress count is skipped")
    local copy = {}
    for i, e in ipairs(progress) do copy[i] = e end
    local store = History.Attach({ version = 2, events = copy, archivedCells = {} })
    local dropped = History.Compact(store, 5, R)
    ok(dropped == 5, "corrupt save: progress count string does not prevent compaction")

    local stD = R.FromEvents({}, { ["deaths:1429:11-15"] = { key = "deaths:1429:11-15", hours = 5, count = 1, n = "3", m2 = 0 } }, nil)
    local d = stD.cells["deaths:1429:11-15"]
    local okD = pcall(Lr.Deaths, Lr.Cells(R.List(stD.cells)), 1429, 12)
    ok(okD and d and d.n == 3 and d.hours == 5, "corrupt save: death cell with string n is repaired to a number")
end

-- Continuous kill-time basis, and remaining saved-data guard
do
    local E, Lr, R = QM.Logic.Estimate, QM.Logic.Learn, QM.Data.Rates
    local f = {
        questId = 99921, name = "Prior Test", level = 20, xp = 1000,
        objectives = { { n = 1, type = "monster", count = 1, mobLevelMin = 20, mobLevelMax = 20,
                         locations = { { uiMapId = 1431, x = 0.5, y = 0.5 } } } },
    }
    local function questSec(cells)
        local items = E.Work(f, { level = 20, cells = cells, who = { char = "A" } })
        return items[1].rate.value
    end
    local none = questSec({})
    local model = Lr.ModelKillSeconds(0, false)
    local one = { ["kill:+0:normal"] = { key = "kill:+0:normal", n = 1, mean = model, m2 = 0 } }
    local many = { ["kill:+0:normal"] = { key = "kill:+0:normal", n = 12, mean = model, m2 = 0 } }
    local farmNone = E.FarmRate(20, false, { level = 20, cells = {}, rested = 0 })
    local farmOne = E.FarmRate(20, false, { level = 20, cells = one, rested = 0 })
    ok(near(none, model) and near(questSec(one), none) and near(questSec(many), none) and near(farmNone, farmOne),
        "kill speed: no samples and samples at the prior give the same full-cycle time for quests and farming")

    local ev = { { type = "kill", t = 1, cycleSeconds = 30, mobLevel = 20, level = 20 } }
    local ok1, st1 = pcall(R.FromEvents, ev, { ["kill:+0:normal"] = { mean = 40, hours = 1 } }, nil)
    local c1 = ok1 and st1.cells["kill:+0:normal"]
    ok(ok1 and c1 and type(c1.n) == "number" and c1.hours == nil,
        "corrupt save: kill cell with stray hours and no n does not throw")
    local ok2, st2 = pcall(R.FromEvents, ev, { ["kill:+0:normal"] = { n = 3, mean = 40, m2 = 0, hours = 1 },
                                               ["deaths:1431:21-25"] = { hours = 2, count = 1 } }, nil)
    local c2 = ok2 and st2.cells["kill:+0:normal"]
    ok(ok2 and c2 and c2.n == 4 and st2.cells["deaths:1431:21-25"].hours == 2,
        "corrupt save: stray hours are removed from a kill cell while death cells keep their hours")
end

-- Off-prior kill samples and invalid saved sample counts
do
    local E, Lr, R = QM.Logic.Estimate, QM.Logic.Learn, QM.Data.Rates
    local prior = Lr.ModelKillSeconds(0, false)
    local expectedOne = { [30] = 39.230769, [48] = 40.615385, [60] = 41.538462 }
    local baseFarm = E.FarmRate(20, false, { level = 20, cells = {}, rested = 0 })
    for _, sample in ipairs({ 30, 48, 60 }) do
        local previous = prior
        local gradual = true
        local oneFarm
        for _, n in ipairs({ 1, 3, 12, 48 }) do
            local cells = { ["kill:+0:normal"] = { key = "kill:+0:normal", n = n, mean = sample, m2 = 0 } }
            local k = Lr.Kill(cells, 0, false)
            local want = (n * sample + 12 * prior) / (n + 12)
            local moved = (sample < prior) and k.value < previous or (sample > prior) and k.value > previous
            local between = k.value >= math.min(prior, sample) and k.value <= math.max(prior, sample)
            if not (near(k.value, want) and moved and between) then gradual = false end
            if n == 1 then
                oneFarm = E.FarmRate(20, false, { level = 20, cells = cells, rested = 0 })
                if not near(k.value, expectedOne[sample]) then gradual = false end
                if math.abs(k.value - prior) >= math.abs(sample - prior) / 5 then gradual = false end
            end
            previous = k.value
        end
        local farmMoved = (sample < prior) and oneFarm > baseFarm or (sample > prior) and oneFarm < baseFarm
        ok(gradual and farmMoved,
            "kill speed: one sample at " .. sample .. " s moves gradually from 40 s, and more samples move further toward it")
    end

    local bad = {
        { label = "-1", value = -1 }, { label = "-12", value = -12 },
        { label = "NaN", value = 0 / 0 }, { label = "infinity", value = math.huge },
        { label = "negative infinity", value = -math.huge }, { label = "text", value = "garbage" },
        { label = "negative text", value = "-3" }, { label = "table", value = {} },
        { label = "boolean", value = true },
    }
    local function finite(x) return type(x) == "number" and x == x and x ~= math.huge and x ~= -math.huge end
    local evs = {
        { type = "kill", t = 10, cycleSeconds = 30, mobLevel = 20, level = 20, rank = "normal" },
        { type = "kill", t = 40, cycleSeconds = 30, mobLevel = 20, level = 20, rank = "normal" },
    }
    for _, b in ipairs(bad) do
        local function cell() return { key = "kill:+0:normal", n = b.value, mean = 40, m2 = 0 } end
        local key = "kill:+0:normal"
        local okLoad, loaded = pcall(R.FromEvents, {}, { [key] = cell() }, nil)
        local okFeed, fed = pcall(R.FromEvents, evs, { [key] = cell() }, nil)
        local lc = okLoad and loaded.cells[key]
        local fc = okFeed and fed.cells[key]
        local okDirect, direct = pcall(E.FarmRate, 20, false, { level = 20, cells = { [key] = cell() }, rested = 0 })
        local okAdd, added = pcall(R.Add, { [key] = cell() }, key, 30)
        local loadFarm = lc and E.FarmRate(20, false, { level = 20, cells = Lr.Cells(R.List(loaded.cells)), rested = 0 })
        local feedFarm = fc and E.FarmRate(20, false, { level = 20, cells = Lr.Cells(R.List(fed.cells)), rested = 0 })
        ok(okLoad and okFeed and lc and fc and lc.n == 0 and fc.n == 2 and near(fc.mean, 30)
           and near(loadFarm, baseFarm) and finite(feedFarm)
           and okDirect and near(direct, baseFarm)
           and okAdd and added.n == 1 and near(added.mean, 30),
           "corrupt save: n = " .. b.label .. " is ignored and FarmRate stays a finite number")
    end
end

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
