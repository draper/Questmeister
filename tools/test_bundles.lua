-- BundleBuilder: the credit ledger counts each kill once, a shared NPC is one stop, travel is
-- charged once per loop, and the hard rules run before scoring (OPTIMIZER.md 6.2-6.4).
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

local w = W.World(2)
local z = W.Zone(w, 1, "Testvale", 0, 0, 18, 22)
local npc = W.Npc(w, z, 0.3, 0.3)
local site = W.Spot(z, 0.6, 0.6)
local kill = W.Quest(w, { level = 20, xp = 1200, giver = npc, objectives = { { type = "monster", count = 10, level = 20, site = site, spawns = 40 } } })
local loot = W.Quest(w, { level = 20, xp = 1200, giver = npc, objectives = { { type = "item", count = 4, level = 20, site = site, spawns = 40, dropRate = 0.5 } } })
W.Share(kill, loot)
local far = W.Quest(w, { level = 20, xp = 1200, giver = W.Npc(w, z, 0.9, 0.1), objectives = { { type = "monster", count = 6, level = 20, site = W.Spot(z, 0.95, 0.05), spawns = 40 } } })
local dun = W.Quest(w, { level = 20, xp = 5000, giver = npc, tag = "dungeon", objectives = { { type = "monster", count = 1, level = 22, site = site } } })
local input = { player = W.Player and { key = "char:1", level = 20, xp = 0, xpMax = E.LEVEL_XP[20], rested = 0,
                position = W.Spot(z, 0.3, 0.32), questLog = {}, completed = {}, abandoned = {}, talents = "0/31/20", class = "SHAMAN" },
                facts = { kill, loot, far, dun }, candidates = {}, cells = {}, favor = {}, uiMapId = 1 }
local ctx = Opt.Context(input)
ctx.baseline = 0
local sk, sl, sf = E.Quest(kill, ctx), E.Quest(loot, ctx), E.Quest(far, ctx)
sk.facts, sl.facts, sf.facts = kill, loot, far
local pair = B.Score({ sk, sl }, ctx)
ok(pair.breakdown.sharedKills == 1, "one ledger entry for the shared target")
ok(near(pair.breakdown.mobXp, 10 * E.MobXp(20.5, 20, false), 1), "kills = max(10, 4 / 0.5): mob XP counted once")
local pickups = 0
for _, st in ipairs(pair.stops) do if st.type == "pickup" then pickups = pickups + 1 end end
ok(pickups == 1, "one pickup stop for two quests at the same NPC")
local single = B.Score({ sk }, ctx).breakdown.travelMin + B.Score({ sl }, ctx).breakdown.travelMin
ok(pair.breakdown.travelMin < single, "travel charged once per loop")
ok(pair.xpPerMin > B.Score({ sk }, ctx).xpPerMin, "the shared loop beats either quest alone")
-- Stops come in order: pickup before site before turn-in.
local seen = {}
for i, st in ipairs(pair.stops) do seen[st.type] = seen[st.type] or i end
ok(seen.pickup < seen.site and seen.site < seen.turnin, "pickup, then site, then turn-in")
-- Build: hard rules out first; the dungeon never reaches a bundle.
local plan = Opt.Compute({ player = input.player, facts = input.facts, candidates = {
    { questId = kill.questId, minutes = 1 }, { questId = loot.questId, minutes = 1 }, { questId = far.questId, minutes = 6 },
    { questId = dun.questId, minutes = 1 } }, cells = {}, favor = {}, uiMapId = 1 })
local inBundle = {}
for _, b in ipairs(plan.bundles) do for _, id in ipairs(b.questIds) do inBundle[id] = true end end
local why
for _, f in ipairs(plan.filtered) do if f.questId == dun.questId then why = f.rule end end
ok(not inBundle[dun.questId] and why == "dungeon", "dungeon left out by rule before scoring")
ok(inBundle[kill.questId] and inBundle[loot.questId] and plan.bundles[1].questIds[1] ~= far.questId, "the shared loop leads the plan")
-- Ties break by quest id so the order is stable.
local again = Opt.Compute({ player = input.player, facts = { far, dun, loot, kill }, candidates = {
    { questId = dun.questId, minutes = 1 }, { questId = far.questId, minutes = 6 }, { questId = loot.questId, minutes = 1 },
    { questId = kill.questId, minutes = 1 } }, cells = {}, favor = {}, uiMapId = 1 })
ok(table.concat(again.order, ",") == table.concat(plan.order, ","), "input order does not change the plan")
-- Exploration margin is the settled 5%.
ok(B.EXPLORE == 0.05 and Opt.CANDIDATES == 40 and E.REACH == 15, "settled values: 5% margin, 40 candidates, reach 15")

-- Follow-ups: a set needs the quests a follow-up waits on, and never holds two quests that shut
-- each other out.
local hq = { questId = 9001, facts = { questId = 9001 } }
local fq = { questId = 9002, after = { 9001 }, facts = { questId = 9002, exclusive = { 9003 } } }
local xq = { questId = 9003, facts = { questId = 9003, exclusive = { 9002 } } }
ok(B.Valid({ hq, fq }) and not B.Valid({ fq }), "a follow-up needs its head in the set")
ok(not B.Valid({ hq, fq, xq }) and B.Valid({ hq, xq }), "no two quests that shut each other out")

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
