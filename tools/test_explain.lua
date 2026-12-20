-- Every plan has a complete DecisionRecord whose terms add up to its scores, with runners-up,
-- filtered quests and version stamps; the chat lines for /qm plan.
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

-- A hub zone: six quests around two NPCs, one chain, one quest after a prerequisite.
local w = W.World(7)
local z = W.Zone(w, 1, "Testvale", 0, 0, 18, 22)
local made = W.Fill(w, z, { count = 6, hubs = 2, lo = 19, hi = 21 })
local npc = W.Npc(w, z, 0.5, 0.5)
local head1 = W.Quest(w, { level = 20, xp = W.QuestXp(20), giver = npc, objectives = { { type = "monster", count = 6, level = 20, site = W.Spot(z, 0.55, 0.55), spawns = 20 } } })
local next1 = W.Quest(w, { level = 21, xp = W.QuestXp(21), giver = npc, prereqsAll = { head1.questId }, objectives = { { type = "object", count = 4, site = W.Spot(z, 0.6, 0.5) } } })
local deep = W.Quest(w, { level = 21, xp = W.QuestXp(21), giver = npc, prereqsAll = { next1.questId }, objectives = { { type = "object", count = 4, site = W.Spot(z, 0.62, 0.5) } } })
head1.unlocks = { next1.questId }
next1.unlocks = { deep.questId }
local facts = {}
for _, f in ipairs(w.quests) do facts[#facts + 1] = f end
local function player(over)
    local p = { key = "char:1", level = 20, xp = 1000, xpMax = E.LEVEL_XP[20], rested = 0, position = W.Spot(z, 0.5, 0.5),
                questLog = {}, completed = {}, abandoned = {}, talents = "0/31/20", class = "SHAMAN", at = 0 }
    for k, v in pairs(over or {}) do p[k] = v end
    return p
end
local function cands(list)
    local out = {}
    for _, f in ipairs(list or facts) do out[#out + 1] = { questId = f.questId, minutes = (E.Leg(W.Spot(z, 0.5, 0.5), f.giver, { travelFactor = function() return 1 end })) } end
    return out
end
local function input(p, list)
    return { player = player(p), facts = list or facts, candidates = cands(list), cells = W.Cells("char:1", 1, 20, 1.0, 10), favor = {}, uiMapId = 1, now = 0 }
end

local inp = input()
local plan = Opt.Compute(inp)
ok(#plan.bundles >= 2, "a plan with at least two bundles")
local okSum, okMin, okRate = true, true, true
for _, b in ipairs(plan.bundles) do
    local k = b.breakdown
    if not near(b.xp, k.questXp + k.mobXp + k.chainXp, 1e-6) then okSum = false end
    if not near(b.minutes, k.travelMin + k.turninMin + k.workMin, 1e-6) then okMin = false end
    if not near(b.xpPerMin, b.xp / b.minutes, 1e-9) then okRate = false end
end
ok(okSum, "bundle XP = quest + mob + chain XP")
ok(okMin, "bundle minutes = travel + stops + work")
ok(okRate, "bundle score = XP / minutes")
local okQ = true
for _, b in ipairs(plan.bundles) do
    for _, s in ipairs(b.members) do
        if not near(s.xp.total, s.xp.quest + s.xp.mobShare + s.xp.chain, 1e-6) then okQ = false end
        if not near(s.minutes.total, s.minutes.travelShare + s.minutes.turnin + (s.minutes.objective + s.minutes.risk) / s.guide.Gfaded, 1e-6) then okQ = false end
    end
end
ok(okQ, "every quest's terms add up to its own XP and minutes")
local rec = X.Record(plan, inp)
ok(rec.engine == "0.2.7.47" and rec.weights and rec.trigger, "record carries engine and weights stamps")
ok(#rec.quests >= 1 and #rec.runnersUp == #plan.bundles - 1, "record lists every quest and the runners-up")
for _, r in ipairs(rec.runnersUp) do if not (r.lostBy >= 0 and r.why) then okQ = false end end
ok(okQ, "runners-up say how much they lost by and why")
ok(rec.baselineXpPerMin and rec.baselineXpPerMin > 0, "record carries the farming baseline")
local filteredNext = false
local filteredFollow = false
for _, f in ipairs(rec.filtered) do
    if f.questId == deep.questId and f.rule == "prereq" then filteredNext = true end
    if f.questId == next1.questId then filteredFollow = true end
end
ok(filteredNext, "a quest two steps after a prerequisite is listed as filtered with its rule")
ok(not filteredFollow, "a follow-up of a quest in reach is not listed as filtered")
local lines = X.Lines(plan, false, 3)
local b2 = lines[2]:match("^Next: ") and lines[3] or lines[2]
ok(lines[1]:match("^Engine off") and b2:match("^1%. [%d,]+ XP/hr"), "chat lines: engine state, then bundles with XP/hr")
ok(b2:match("beats farming") or b2:match("under farming"), "each bundle line says how it compares with farming")
local q = plan.bundles[1].questIds[1]
local ql = X.QuestLines(plan, q)
ok(#ql == 3 and ql[2]:match("^XP: quest"), "/qm plan <id> prints the quest's terms")
ok(X.QuestLines(plan, deep.questId)[1]:match("left out: prereq"), "/qm plan <id> on a filtered quest names the rule")

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
