-- Quest gap (OPTIMIZER.md 9.5): when the quests in reach are mostly too high and the best local
-- bundle is under farming, the plan says so (reason questGap) and lists farming and lower quests,
-- best first, without dungeons; at the target level the advice stops.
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

local w = W.World(101)
local high = W.Zone(w, 1440, "Highfen", 12000, 3000, 28, 29)
local low = W.Zone(w, 1441, "Lowmeadow", 15000, 3000, 23, 25)
W.Fill(w, high, { count = 8, hubs = 2, lo = 28, hi = 28, types = { "monster", "item" } })
W.Fill(w, low, { count = 8, hubs = 2, lo = 23, hi = 25 })
local dnpc = W.Npc(w, high, 0.5, 0.52)
local dun = W.Quest(w, { level = 24, xp = 9000, giver = dnpc, tag = "dungeon", objectives = { { type = "monster", count = 1, level = 24, site = W.Spot(high, 0.5, 0.5) } } })
local here = W.Spot(high, 0.5, 0.5)
local function inputAt(level)
    local cands = {}
    for _, f in ipairs(w.quests) do
        cands[#cands + 1] = { questId = f.questId, minutes = E.Leg(here, f.giver, { travelFactor = function() return 1 end }) }
    end
    return { player = { key = "char:1", level = level, xp = 0, xpMax = E.LEVEL_XP[level], rested = 0, position = here,
                        questLog = {}, completed = {}, abandoned = {}, talents = "0/31/20", class = "SHAMAN", at = 0 },
             facts = w.quests, candidates = cands, cells = W.Cells("char:1", 1440, level, 1.0, 12), favor = {}, uiMapId = 1440,
             zoneNames = { [1440] = "Highfen", [1441] = "Lowmeadow" }, now = 0 }
end
local plan = Opt.Compute(inputAt(24))
local adv = plan.zoneAdvice
ok(adv ~= nil and adv.reason == "questGap", "quest gap found with reason questGap")
ok(adv and adv.targetLevel and adv.targetLevel > 24 and adv.targetLevel <= 30, "a target level L* a few levels up")
ok(adv and adv.xpNeeded and adv.xpNeeded > 0, "XP needed to reach L*")
local byAction = {}
for _, o in ipairs(adv and adv.options or {}) do byAction[o.action] = o end
ok(byAction.farm and byAction.quests, "options: farming and lower-level quests")
local sorted = true
for i = 2, #(adv and adv.options or {}) do
    if adv.options[i].xpPerHour > adv.options[i - 1].xpPerHour then sorted = false end
end
ok(sorted, "options best first by XP per hour")
local okReason = true
for _, o in ipairs(adv and adv.options or {}) do if type(o.reason) ~= "string" or o.reason == "" then okReason = false end end
ok(okReason, "every option has a reason")
ok(adv and not tostring(adv.text):lower():match("dungeon"), "dungeons are never suggested")
local dunOut = false
for _, f in ipairs(plan.filtered) do if f.questId == dun.questId and f.rule == "dungeon" then dunOut = true end end
ok(dunOut, "the dungeon quest stays filtered")
local lines = X.Lines(plan, true, 3)
local has = false
for _, l in ipairs(lines) do if l:match("too high") then has = true end end
ok(has, "/qm plan prints the gap advice")
-- At the target level the gap is closed.
local at = Opt.Compute(inputAt(adv and adv.targetLevel or 26))
ok(at.zoneAdvice == nil, "no advice once the character reaches L*")
-- No gap in a level-appropriate zone.
local plain = Opt.Compute((function()
    local i = inputAt(24)
    i.player.position = W.Spot(low, 0.5, 0.5)
    i.uiMapId = 1441
    return i
end)())
ok(plain.zoneAdvice == nil, "no gap advice where the quests fit")

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
