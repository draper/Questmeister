-- Order compare: with neutral inputs (no objective counts, no samples, no guide favor, default
-- rules) each quest's estimate equals today's XP per minute (XP over formula minutes plus travel)
-- and the single-quest order matches today's order.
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

local w = W.World(11)
local z = W.Zone(w, 1, "Testvale", 0, 0, 18, 22)
local r = w.rng
local here = W.Spot(z, 0.5, 0.5)
local facts, cands = {}, {}
for i = 1, 12 do
    local npc = W.Npc(w, z, r.next(), r.next())
    local objs = {}
    for k = 1, r.int(0, 3) do objs[k] = { type = "monster", level = 20, site = W.Spot(z, r.next(), r.next()) } end
    local f = W.Quest(w, { level = r.int(18, 22), xp = W.QuestXp(r.int(18, 22)), giver = npc, objectives = objs })
    for _, o in ipairs(f.objectives) do o.count = nil end            -- neutral: no counts
    facts[#facts + 1] = f
    cands[#cands + 1] = { questId = f.questId, minutes = r.int(1, 12) + r.next() }
end
local input = { player = { key = "char:1", level = 20, xp = 0, xpMax = E.LEVEL_XP[20], rested = 0, position = here, questLog = {},
                           completed = {}, abandoned = {}, talents = "0/31/20", class = "SHAMAN" },
                facts = facts, candidates = cands, cells = {}, favor = {}, uiMapId = 1 }
local ctx = Opt.Context(input)
local legacy, engine, same = {}, {}, true
for i, f in ipairs(facts) do
    local n = #f.objectives
    local formula = (n == 0) and 2 or (3 + n * 3)
    local xp = E.QuestXp(f.xp, 20, f.level)
    local travel = cands[i].minutes
    if n > 0 then
        local at = f.giver
        for _, o in ipairs(f.objectives) do
            local site = E.SiteOf(o, f.giver)
            if site then travel = travel + E.Leg(at, site, ctx); at = site end
        end
        if f.turnIn then travel = travel + E.Leg(at, f.turnIn, ctx) end
    end
    legacy[i] = { id = f.questId, rate = xp / (formula + travel) }
    local s = E.Quest(f, ctx)
    engine[i] = { id = f.questId, rate = s.xpPerMin }
    if not near(s.xpPerMin, legacy[i].rate, 1e-9) then same = false end
end
ok(same, "each neutral estimate equals today's XP/min")
local function order(list)
    table.sort(list, function(a, b) if a.rate ~= b.rate then return a.rate > b.rate end return a.id < b.id end)
    local ids = {}
    for _, x in ipairs(list) do ids[#ids + 1] = x.id end
    return table.concat(ids, ",")
end
ok(order(legacy) == order(engine), "the single-quest order matches today's order")
ok(L.Settings.defaults.optimizerEngine == true, "the engine setting defaults on")

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
