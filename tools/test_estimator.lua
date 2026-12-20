-- Estimator terms: quest XP falloff, mob XP, drops, risk, guide favor and its fade, the speed
-- blend with its clamp and fallback cells, and chain value at depth 1 (OPTIMIZER.md 4, 6, 7).
-- Usage: lua5.1 tools/<this file> <repo>

local REPO = arg[1] or "."
local passed, failed = 0, 0
local function ok(cond, name)
    if cond then passed = passed + 1 io.write("PASS ", name, "\n")
    else failed = failed + 1 io.write("FAIL ", name, "\n") end
end
local function near(a, b, eps) return type(a) == "number" and type(b) == "number" and math.abs(a - b) <= (eps or 1e-6) end
local load = dofile(REPO .. "/tools/layers_load.lua")
local QM = load(REPO)
local W = dofile(REPO .. "/tools/optimizer_world.lua")
W.Attach(QM)
local L = QM.Logic
local E, Lr, B, Opt, St, X, Rules = L.Estimate, L.Learn, L.Bundles, L.Optimizer, L.Stall, L.Explain, L.Rules

-- Quest XP by level difference, rounded to 5.
ok(E.QuestXp(1000, 20, 20) == 1000 and E.QuestXp(1000, 25, 20) == 1000, "full quest XP up to 5 levels over")
ok(E.QuestXp(1000, 26, 20) == 800 and E.QuestXp(1000, 27, 20) == 600 and E.QuestXp(1000, 29, 20) == 200
   and E.QuestXp(1000, 40, 20) == 100, "falloff 80/60/.../10 percent past 5 levels")
ok(E.QuestXp(333, 27, 20) == 200, "falloff rounds to 5 XP")

-- Mob XP: even, higher capped at +4, lower, gray, elite.
local even = E.MobXp(20, 20, false)
ok(even > 0 and near(E.MobXp(20, 20, true), even * 2), "elite mobs give twice the XP")
ok(E.MobXp(30, 20, false) == E.MobXp(24, 20, false) and E.MobXp(24, 20, false) > even, "XP for higher mobs caps at +4")
ok(E.MobXp(18, 20, false) < even and E.MobXp(18, 20, false) > 0, "lower (green) mobs give less")
ok(E.MobXp(E.GrayLevel(20), 20, false) == 0, "gray mobs give nothing")

-- Drops: kills = need / drop rate, the default rate is a flagged guess.
local w = W.World(1)
local z = W.Zone(w, 1, "Testvale", 0, 0, 18, 22)
local npc = W.Npc(w, z, 0.5, 0.5)
local site = W.Spot(z, 0.55, 0.5)
local qItem = W.Quest(w, { level = 20, xp = 1200, giver = npc, objectives = { { type = "item", count = 5, level = 20, site = site, spawns = 30 } } })
local qKnown = W.Quest(w, { level = 20, xp = 1200, giver = npc, objectives = { { type = "item", count = 5, level = 20, site = site, spawns = 30, dropRate = 0.5 } } })
local function ctx(over)
    local c = { level = 20, xp = 0, xpMax = E.LEVEL_XP[20], rested = 0, position = W.Spot(z, 0.5, 0.5), uiMapId = 1, cells = {},
                who = { char = "char:1", talents = "0/31/20", class = "SHAMAN" }, favor = {}, progress = {}, inLog = {},
                complete = {}, completed = {}, hidden = {}, facts = { [qItem.questId] = qItem, [qKnown.questId] = qKnown },
                rules = Rules.Merge(), legMinutes = {} }
    for k, v in pairs(over or {}) do c[k] = v end
    c.travelFactor = function() return 1 end
    c.deathRate = Lr.H0
    return c
end
local items = E.Work(qItem, ctx())
ok(near(items[1].kills, 5 / E.DROP) and items[1].guess[1] == "default drop rate", "unknown drop rate: 1 / 0.25 kills per item, flagged")
local itemsK = E.Work(qKnown, ctx())
ok(near(itemsK[1].kills, 10), "known drop rate 0.5: two kills per item")
local s1, s2 = E.Quest(qItem, ctx()), E.Quest(qKnown, ctx())
ok(s1.confidence.guess and s1.xpPerMin < s2.xpPerMin, "the guessed quest is a guess and slower")

-- Risk grows with the level gap; elites add more.
local rEven = E.Risk({ mobLevel = 20, elite = false, seconds = 600, kills = 10 }, ctx())
local rHigh = E.Risk({ mobLevel = 23, elite = false, seconds = 600, kills = 10 }, ctx())
local rElite = E.Risk({ mobLevel = 23, elite = true, seconds = 600, kills = 10 }, ctx())
ok(rHigh > rEven and rElite > rHigh, "death risk rises with level gap and elite rank")

-- Guide favor: G inside the band, fading to 1 four levels out; empty table means 1.
local favor, G, Gf = E.Favor({ favor = "both", levelBand = "18-22" }, 20)
ok(favor == "both" and G > 1 and near(Gf, G), "favor in band applies fully")
local _, G2, Gf2 = E.Favor({ favor = "both", levelBand = "18-22" }, 24)
ok(near(Gf2, 1 + (G2 - 1) * 0.5), "two levels outside the band: half the lift")
local _, _, Gf3 = E.Favor({ favor = "both", levelBand = "18-22" }, 26)
ok(near(Gf3, 1), "four levels outside the band: no lift")
local fNone, Gn = E.Favor(nil, 20)
ok(fNone == "none" and Gn == 1, "no favor row: neutral")
local sFav = E.Quest(qKnown, ctx({ favor = { [qKnown.questId] = { questId = qKnown.questId, favor = "both", levelBand = "18-22" } } }))
ok(sFav.xpPerMin > s2.xpPerMin and near(sFav.xp.total, s2.xp.total), "favor lifts the score, never the XP")

-- Speeds: blend, clamp and fallback tiers.
local b1 = Lr.Blend({ key = "k", n = 3, mean = 20 }, 10, "T1")
ok(near(b1.factor, 1.5) and not b1.clamped, "three samples at twice the model blend to 1.5")
local b2 = Lr.Blend({ key = "k", n = 50, mean = 100 }, 10, "T1")
ok(b2.factor == 1.5 and b2.clamped, "a far slower player clamps at 1.5")
local b3 = Lr.Blend({ key = "k", n = 50, mean = 1 }, 10, "T1")
ok(b3.factor == 0.7 and b3.clamped, "a far faster player clamps at 0.7")
local keys = Lr.ObjectiveKeys("char:1", 1, 20, "0/31/20", "monster", "SHAMAN")
ok(keys[1]:match("^objective:") and keys[2]:match("^objective2:") and keys[3]:match("^objective3:") and keys[4]:match("^objective4:"),
   "objective keys most specific first")
local cells = { [keys[1]] = { key = keys[1], n = 2, mean = 30 }, [keys[2]] = { key = keys[2], n = 5, mean = 12 } }
ok(Lr.Estimate(cells, keys, 10).tier == "T2", "a thin T1 cell falls back to the filled T2 cell")
cells[keys[2]] = nil
cells[keys[4]] = { key = keys[4], n = 4, mean = 11 }
ok(Lr.Estimate(cells, keys, 10).tier == "T4", "falls back through objective3 to objective4")
local none = Lr.Estimate({}, keys, 10)
ok(none.tier == "T5" and none.factor == 1, "no filled cell: the model")

-- Speeds never change XP: same quest, slower cells, same XP, more minutes.
local qKill = W.Quest(w, { level = 20, xp = 1200, giver = npc, objectives = { { type = "monster", count = 8, level = 20, site = site, spawns = 30 } } })
local slow = W.Cells("char:1", 1, 20, 1.5, 20)
local sBase, sSlow = E.Quest(qKill, ctx()), E.Quest(qKill, ctx({ cells = Lr.Cells(slow) }))
ok(near(sSlow.xp.total, sBase.xp.total) and sSlow.minutes.total > sBase.minutes.total, "calibration moves time only")
ok(sSlow.speeds.tier == "T1" and sBase.speeds.tier == "T5", "measured cells used when filled, the model otherwise")

-- Chain value at depth 1: lambda * 15 / (15 + leg) * follow-up XP; exclusive branches count once.
local fu1 = W.Quest(w, { level = 21, xp = 2000, giver = npc, objectives = {} })
local fu2 = W.Quest(w, { level = 21, xp = 1500, giver = npc, objectives = {} })
fu1.prereqsAll, fu2.prereqsAll = { 1 }, { 1 }
fu1.exclusive, fu2.exclusive = { fu2.questId }, { fu1.questId }
local head1 = W.Quest(w, { id = 1, level = 20, xp = 1000, giver = npc, objectives = {} })
head1.unlocks = { fu1.questId, fu2.questId }
local c = ctx({ facts = { [1] = head1, [fu1.questId] = fu1, [fu2.questId] = fu2 } })
local leg = E.Leg(head1.turnIn, fu1.giver, c)
ok(near(E.Chain(head1, c), E.LAMBDA * 15 / (15 + leg) * 2000, 1e-6), "chain value: the better exclusive branch, scaled by reach")
c.completed = { [fu1.questId] = true }
c.chainCache = nil
ok(E.Chain(head1, c) == 0, "a done follow-up counts nothing and closes its exclusive branch")
c.completed = {}
c.inLog = { [fu1.questId] = true, [fu2.questId] = true }
c.chainCache = nil
ok(E.Chain(head1, c) == 0, "follow-ups already in the log add nothing")

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
