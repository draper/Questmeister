-- Fixes after the 0.2.7.41 in-game run: picks under the farming rate, punctuation after quest
-- names, material and crate quests, currency quest XP, sea crossings, per-character flight points.
-- Usage: lua5.1 tools/test_plan_fixes.lua <repo>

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
local E, Opt, X, Rules = L.Estimate, L.Optimizer, L.Explain, L.Rules

-- ------------------------------------------------------------------ punctuation
ok(X.Stop("You're Hired!") == "" and X.Stop("Wanted?") == "" and X.Stop("Done.") == "", "no full stop after a name ending in ! ? or .")
ok(X.Stop("The Brassbolts Brothers") == ".", "a full stop after a plain name")

-- ------------------------------------------------------------------ materials
local giver = { actor = "npc:256390", uiMapId = 1, x = 0.5, y = 0.5 }
local hired = { questId = 100360, name = "You're Hired!", level = 60, requiredLevel = 1, giver = giver, turnIn = giver,
    objectiveLines = "Complete 3 shipments by delivering stocked crates to Marcy Baker at Three Corners in Redridge Mountains.",
    objectives = { { type = "monster", targetIds = { "npc:256390" }, count = 5 } } }
ok(Rules.NeedsMaterials(hired, {}), "a shipment quest delivered to its own giver needs materials")
ok(not Rules.Check(hired, { level = 30 }), "and is left out")
ok(select(2, Rules.Check(hired, { level = 30 })) == "materials", "left out with the reason materials")
local speak = { questId = 2744, level = 60, requiredLevel = 45, giver = { actor = "npc:7783" },
    objectiveLines = "Speak with Loramus Thalipedes in Azshara.",
    objectives = { { type = "monster", targetIds = { "npc:7783" } } } }
ok(not Rules.NeedsMaterials(speak, {}), "a talk-to objective on the giver is not a material quest")
local crate = { questId = 91899, name = "A Sealed Crate", level = 60, requiredLevel = 1, giver = giver, turnIn = giver,
    objectives = { { type = "item", itemId = 248765, itemSources = 0, count = 1 } } }
ok(Rules.NeedsMaterials(crate, {}), "a crate item that nothing drops needs materials")
ok(not Rules.NeedsMaterials(crate, { bags = { [248765] = 1 } }), "unless the item is in the bags")
local label = { questId = 98247, giver = giver, objectives = { { type = "item", itemId = 280179, itemSources = 0, itemStarts = 98247 } } }
ok(not Rules.NeedsMaterials(label, {}), "an item that starts its own quest is provided")
local helmets = { questId = 1179, sourceItemId = 5849, objectives = { { type = "item", itemId = 5849, itemSources = 0 } } }
ok(not Rules.NeedsMaterials(helmets, {}), "a quest's own source item is provided")
local drops = { questId = 5, objectives = { { type = "item", itemId = 100, itemSources = 3, count = 8 } } }
ok(not Rules.NeedsMaterials(drops, {}), "an item that drops from mobs or objects is normal work")

-- ------------------------------------------------------------------ currency XP
ok(E.CurrencyQuest({ level = 60, requiredLevel = 1 }), "level 60 from level 1 is a currency quest")
ok(not E.CurrencyQuest({ level = 30, requiredLevel = 28 }), "an ordinary quest is not")
local ctx = { level = 30, xp = 0, xpMax = E.LEVEL_XP[30], rested = 0, position = giver, uiMapId = 1, cells = {},
              who = {}, favor = {}, progress = {}, inLog = {}, complete = {}, completed = {}, hidden = {},
              travelFactor = function() return 1 end, legCache = {} }
local s = E.Quest({ questId = 91899, level = 60, requiredLevel = 1, giver = giver, turnIn = giver, objectives = {} }, ctx)
ok(s.xp.base == 0, "a currency quest with no XP in the data is kept at 0 XP, not level-60 XP (" .. tostring(s.xp.base) .. ")")
local s2 = E.Quest({ questId = 7, level = 30, requiredLevel = 26, giver = giver, turnIn = giver,
    objectives = { { type = "monster", count = 5, text = "Kill 5 wolves." } } }, ctx)
ok(s2.xp.base == E.GuessXp(30, 30), "an ordinary quest with no XP still gets the level estimate")

-- ------------------------------------------------------------------ sea crossings
local ek = { uiMapId = 1, x = 0.5, y = 0.5, world = { wx = 0, wy = 0, instance = 0 } }
local kal = { uiMapId = 2, x = 0.5, y = 0.5, world = { wx = 3000, wy = 0, instance = 1 } }
local crossings = { { a = { world = { wx = 1000, wy = 0, instance = 0 } }, b = { world = { wx = 0, wy = 0, instance = 1 } }, ride = 4 } }
local m, how = E.Leg(ek, kal, { crossings = crossings })
local want = 0.4 + (1000 + 3000) / E.RUN_YARDS_PER_MIN * E.ROUTE_PAD + E.SEA_WAIT + 4
ok(how == "sea" and math.abs(m - want) < 1e-6, "a leg to the other continent goes by boat (" .. tostring(how) .. ", " .. tostring(m) .. ")")
local _, how2 = E.Leg(ek, kal, {})
ok(how2 == "other", "without crossing data the leg stays a fallback")

-- ------------------------------------------------------------------ picks under farming
local w = W.World(7)
local z = W.Zone(w, 1, "Testvale", 0, 0, 18, 22)
W.Fill(w, z, { count = 6, hubs = 2, lo = 19, hi = 21 })
local facts = {}
for _, f in ipairs(w.quests) do facts[#facts + 1] = f end
local p = { key = "char:1", level = 20, xp = 1000, xpMax = E.LEVEL_XP[20], rested = 0, position = W.Spot(z, 0.5, 0.5),
            questLog = {}, completed = {}, abandoned = {}, talents = "0/31/20", class = "SHAMAN", at = 0 }
local cands = {}
for _, f in ipairs(facts) do cands[#cands + 1] = { questId = f.questId, minutes = 2 } end
local plan = Opt.Compute({ player = p, facts = facts, candidates = cands, cells = W.Cells("char:1", 1, 20, 1.0, 10),
                           favor = {}, uiMapId = 1, now = 0 })
ok(#plan.bundles > 0 and plan.picks ~= nil, "a plan lists its picks")
local good = true
for _, b in ipairs(plan.picks) do if b.xpPerMin < plan.baselineXpPerMin then good = false end end
ok(good, "every pick is at least as good as farming here")
-- Force the baseline above every bundle.
local hi = { level = plan.level, scoredCount = plan.scoredCount, filtered = {}, baselineXpPerMin = 1e6,
             bundles = plan.bundles, picks = {}, farmTop = true }
local t2 = table.concat(X.Lines(hi, true, 3), "\n")
ok(t2:find("farm here", 1, true) and not t2:find("\n1. ", 1, true), "when nothing beats farming, the plan says farm here and lists no quest")
local nm = { level = 30, scoredCount = 1, filtered = {}, baselineXpPerMin = 100,
    bundles = { { members = { { name = "You're Hired!", questId = 1 } }, xp = 100, minutes = 5, xpPerMin = 200, breakdown = {}, why = {}, questIds = { 1 }, stops = {} } } }
nm.picks = nm.bundles
local t3 = table.concat(X.Lines(nm, true, 3), "\n")
ok(not t3:find("Hired!.", 1, true) and t3:find("Hired!", 1, true), "no double punctuation after You're Hired! (" .. tostring(t3:match("[^\n]*Hired[^\n]*")) .. ")")

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
