-- The simulated player for the replay gate. Plain Lua 5.1.
-- The player always follows the policy it is given. Time advances by the calibrated execution
-- speeds (Logic/Learn.lua over the start state's cells); quest XP, kill XP and drops come from the
-- quest data (true drop rates, which the engine may not know). Nothing here imitates a recorded
-- player: the policies are the engine, today's Zone Feed ranking ("engine on main"), today's
-- tracker order, a single-quest estimate ranking and mob farming.
-- A run can use a perturbed true world (Sim.Truth): objective speeds off by up to 30%, a travel
-- factor per zone and a mob density per target. The engine still plans on its own model and
-- cells; only the simulated player's clock follows the true world.
-- Usage: local Sim = dofile(REPO .. "/tools/replay_sim.lua"); Sim.Attach(QM)

local Sim = { HORIZON = 60, FARM_STEP = 5, GUARD = 400 }
local QM, E, Lr, Rules, Opt

function Sim.Attach(qm)
    QM = qm
    E, Lr, Rules, Opt = qm.Logic.Estimate, qm.Logic.Learn, qm.Logic.Rules, qm.Logic.Optimizer
end

local CLIENT = { monster = "monster", killcredit = "monster", item = "item", object = "object", spell = "event" }

-- A fresh run from a start state: { world, state, cells, favor, rules }.
function Sim.New(start)
    local st = start.state
    local s = {
        truth = start.truth,
        start = start, byId = start.world.byId, facts = start.world.quests, cells = Lr.Cells(start.cells or {}),
        level = st.level, xp = st.xp or 0, rested = st.rested or 0, pos = st.pos, t = 0, gained = 0,
        log = {}, order = {}, completed = {}, killed = {}, rules = Rules.Merge(start.rules), favor = start.favor or {},
        who = { char = "char:1", talents = "0/31/20", class = "SHAMAN" }, actions = 0, here = nil,
    }
    s.xpMax = E.LEVEL_XP[s.level]
    s.startHave = {}
    for _, id in ipairs(st.completed or {}) do s.completed[id] = true end
    for _, q in ipairs(st.log or {}) do
        local have = {}
        for i, o in ipairs(s.byId[q.id].objectives) do have[i] = (q.have and q.have[i]) or (q.complete and o.count) or 0 end
        s.log[q.id] = { have = have }
        s.startHave[q.id] = { unpack(have) }
        s.order[#s.order + 1] = q.id
    end
    return s
end

local function gain(s, amount)
    s.xp = s.xp + amount
    s.gained = s.gained + amount
    while s.xpMax and s.xp >= s.xpMax and s.level < 60 do
        s.xp = s.xp - s.xpMax
        s.level = s.level + 1
        s.xpMax = E.LEVEL_XP[s.level]
    end
end

local function go(s, to)
    if not to then return end
    if s.pos ~= to then
        local m = E.Leg(s.pos, to)
        local tr = s.truth and s.truth.travel[to.uiMapId or 0]
        s.t = s.t + m * (tr or 1)
        s.pos = to
    end
end

-- A stop at an NPC: the fixed time once per visit, then per quest.
local function visit(s, spot, fixed, n)
    local key = spot and (spot.actor or tostring(spot))
    if s.here ~= key then s.t = s.t + fixed end
    s.here = key
    s.t = s.t + E.PER_QUEST * n
end

function Sim.Complete(s, id)
    local q = s.log[id]
    if not q then return false end
    for i, o in ipairs(s.byId[id].objectives) do
        if o.count and (q.have[i] or 0) < o.count - 1e-6 then return false end
    end
    return true
end

function Sim.Pickup(s, ids)
    local n = 0
    for _, id in ipairs(ids) do
        local f = s.byId[id]
        local open = true
        for _, pre in ipairs(f and f.prereqsAll or {}) do if not s.completed[pre] then open = false end end
        if f and open and not s.log[id] and not s.completed[id] then
            go(s, f.giver)
            local have = {}
            for i in ipairs(f.objectives) do have[i] = 0 end
            s.log[id] = { have = have }
            s.order[#s.order + 1] = id
            n = n + 1
        end
    end
    if n > 0 then visit(s, s.pos, E.PICKUP_FIXED, n) end
    return n > 0
end

-- Works one objective of a logged quest to completion at its site. Kills credit every logged
-- objective that wants the same target (kill credit, or drops at the true rate).
function Sim.Work(s, id, i)
    local f, q = s.byId[id], s.log[id]
    local o = f.objectives[i]
    if not (q and o and o.count) or q.have[i] >= o.count - 1e-6 then return false end
    go(s, E.SiteOf(o, s.pos) or s.pos)
    s.here = nil
    local need = o.count - q.have[i]
    local L = s.level
    local seconds, kills = 0, 0
    local truth = s.truth
    local speed = truth and truth.speed[id .. ":" .. i] or 1
    if o.type == "object" then
        seconds = need * Lr.Action(s.cells, s.who, f.giver and f.giver.uiMapId, L, "object").value * speed
        q.have[i] = o.count
    else
        local M = ((o.mobLevelMin or f.level) + (o.mobLevelMax or o.mobLevelMin or f.level)) / 2
        local target = o.targetIds[1]
        local density = truth and truth.density[target] or 1
        local ke = Lr.Kill(s.cells, M - L, o.elite, Lr.SEARCH)
        local tk = ke.value
        -- True world: the kill itself at the objective's speed, the walk between spawns by density.
        if truth then
            local baseKill = math.max(1, tk - Lr.SEARCH)
            tk = baseKill * speed + Lr.SEARCH / density
        end
        local drop = o.type == "item" and (o.trueDrop or E.DROP) or 1
        kills = need / drop
        if o.type == "item" and o.trophyKills and o.trophyKills > 1 and o.count < o.trophyKills then
            kills = kills * o.trophyKills / o.count
        end
        seconds = kills * tk + (o.type == "item" and need * Lr.MODEL_ACTION.item or 0)
        local S = o.spawnCount and o.spawnCount * density
        local before = s.killed[target] or 0
        s.killed[target] = before + kills
        if S and S > 0 then
            seconds = seconds + (math.max(0, s.killed[target] - S) - math.max(0, before - S)) * E.RESPAWN / S
        end
        local h, risk = E.Risk({ kills = kills, mobLevel = M, elite = o.elite, spawnCount = S, seconds = seconds },
                               { level = L, deathRate = Lr.Deaths(s.cells, f.giver and f.giver.uiMapId, L).value })
        s.t = s.t + risk
        local per = E.MobXp(M, L, o.elite)
        local xp = kills * per
        local restBonus = math.min(xp, s.rested)
        s.rested = s.rested - restBonus
        gain(s, xp + restBonus)
        -- Shared credit for other logged objectives on this target.
        for oid, oq in pairs(s.log) do
            local of = s.byId[oid]
            for j, oo in ipairs(of.objectives) do
                if not (oid == id and j == i) and oo.targetIds and oo.targetIds[1] == target and oo.count then
                    local add = oo.type == "item" and kills * (oo.trueDrop or E.DROP) or kills
                    oq.have[j] = math.min(oo.count, (oq.have[j] or 0) + add)
                end
            end
        end
        q.have[i] = o.count
    end
    s.t = s.t + seconds / 60 / (1 - E.WAIT_SHARE)
    return true
end

function Sim.TurnIn(s, ids)
    local n, spot = 0, nil
    for _, id in ipairs(ids) do
        if s.log[id] and Sim.Complete(s, id) then
            local f = s.byId[id]
            go(s, f.turnIn)
            spot = f.turnIn
            gain(s, E.QuestXp(f.xp, s.level, f.level))
            s.log[id] = nil
            s.completed[id] = true
            n = n + 1
        end
    end
    if n > 0 then visit(s, spot, E.TURNIN_FIXED, n) end
    return n > 0
end

-- Does one whole quest: pickup, every objective (nearest first), turn-in.
function Sim.Whole(s, id)
    local did = Sim.Pickup(s, { id })
    local f = s.byId[id]
    for i in ipairs(f.objectives) do did = Sim.Work(s, id, i) or did end
    return Sim.TurnIn(s, { id }) or did
end

-- Independent true farming rate from logged kill-only XP. The two characters are pooled by
-- farming time and transferred to the simulated player's level by the XP of an even-level mob.
function Sim.ReferenceFarm(ref, level, mobLevel, cells)
    local logged = (ref.smellyXp + ref.knoreXp) / (ref.smellySeconds + ref.knoreSeconds) * 60
    local evenXp = 5 * level + 45
    local rate = logged * evenXp / ref.evenMobXp
    local M = mobLevel or (level - 1)
    -- The logged rate is scaled to an even-level mob. Scale again to the mob being farmed,
    -- and to this world's kill speed relative to the model kill time.
    if not E or not Lr then return rate end
    local mobXp = E.MobXp(M, level, false)
    if evenXp > 0 then rate = rate * mobXp / evenXp end
    local model = Lr.ModelKillSeconds(0, false)
    local kill = Lr.Kill(cells, M - level, false)
    if kill and type(kill.value) == "number" and kill.value > 0 and model > 0 then
        rate = rate * model / kill.value
    end
    return rate
end

function Sim.Farm(s, spot, minutes, mobLevel)
    if spot then go(s, spot) end
    s.here = nil
    local ctx = { level = s.level, cells = s.cells, rested = 0, who = s.who }
    local M = mobLevel or (s.level - 1)
    local ref = s.start.state.farmReference
    local rate = ref and Sim.ReferenceFarm(ref, s.level, M, s.cells) or E.FarmRate(M, false, ctx)
    local base = rate * minutes / (s.truth and s.truth.farm or 1)
    local bonus = math.min(base, s.rested)      -- rested doubles kill XP until the pool runs out
    s.rested = s.rested - bonus
    gain(s, base + bonus)
    s.t = s.t + minutes
end

-- The state the engine sees, built from the run (as Data would hand it).
function Sim.Input(s)
    local log = {}
    for _, id in ipairs(s.order) do
        local q = s.log[id]
        if q then
            local progress = {}
            for i, h in ipairs(q.have) do progress[i] = { have = h } end
            log[#log + 1] = { id = id, complete = Sim.Complete(s, id) or nil, progress = progress }
        end
    end
    local p = { key = "char:1", level = s.level, xp = s.xp, xpMax = s.xpMax, rested = s.rested, position = s.pos,
                questLog = log, completed = s.completed, abandoned = {}, talents = "0/31/20", class = "SHAMAN" }
    local cands = {}
    for _, f in ipairs(s.facts) do
        if not s.log[f.questId] and not s.completed[f.questId] then
            cands[#cands + 1] = { questId = f.questId, minutes = (E.Leg(s.pos, f.giver)) }
        end
    end
    local names = {}
    for id, z in pairs(s.start.world.zones) do names[id] = z.name end
    return { player = p, candidates = cands, facts = s.facts, cells = s.start.cells, favor = s.favor,
             rules = s.start.rules, zoneNames = names, uiMapId = s.pos and s.pos.uiMapId }
end

-- ------------------------------------------------------------------ policies
-- Each policy does one step and returns true, or false when it has nothing to do.

-- The player's hard rules hold the simulated player whatever the policy: the rules filter and the
-- deaths-per-hour ceiling (OPTIMIZER.md 6.1), so no baseline wins by doing what the player will not do.
local function eligible(s, f)
    local inLog = {}
    for id in pairs(s.log) do inLog[id] = true end
    if not Rules.Check(f, { level = s.level, completed = s.completed, inLog = inLog }, s.rules) then return false end
    if s.log[f.questId] and Sim.Complete(s, f.questId) then return true end
    s.dangerCtx = s.dangerCtx or {}
    local key = f.questId .. ":" .. s.level
    if s.dangerCtx[key] == nil then
        local ctx = Opt.Context(Sim.Input(s))
        s.dangerCtx[key] = Rules.Danger(E.Quest(f, ctx).risk.deathsPerHour, s.rules)
    end
    return not s.dangerCtx[key]
end

Sim.policies = {}

-- The engine, as it runs in game: it replans on the events that trigger a replan (accept,
-- turn-in, level), and between them the player follows the top bundle's stops in order.
-- Farming is done in FARM_STEP slices with a replan after each.
function Sim.policies.engine(s)
    if not s.plan or s.replan or s.planLevel ~= s.level then
        local input = Sim.Input(s)
        input.committed = s.committed
        s.plan = Opt.Compute(input)
        s.planLevel, s.replan, s.stopAt = s.level, false, 1
        local b = s.plan.bundles[1]
        s.committed = b and b.questIds or nil
    end
    local plan = s.plan
    local b = plan.bundles[1]
    if not b or plan.farmTop then
        local spot = plan.baselineSpot
        Sim.Farm(s, spot and spot.location, Sim.FARM_STEP, spot and spot.mobLevel)
        s.replan = true
        return true
    end
    local st = b.stops[s.stopAt]
    if not st then
        s.replan = true
        return false
    end
    s.stopAt = s.stopAt + 1
    if st.type == "pickup" then
        s.replan = true
        return Sim.Pickup(s, st.questIds)
    end
    if st.type == "turnin" then
        s.replan = true
        return Sim.TurnIn(s, st.questIds)
    end
    local did = false
    for _, id in ipairs(st.questIds) do
        local f = s.byId[id]
        for i, o in ipairs(f.objectives) do
            local site = E.SiteOf(o, s.pos)
            if site and (site == st.location or (E.Yards(site, st.location) or 1e9) <= 150) then
                did = Sim.Work(s, id, i) or did
            end
        end
    end
    return did
end

-- Today's Zone Feed ranking (the engine on main): the best single quest by today's score, done whole.
local function legacyTravel(from, to)
    if not (from and to) then return 8 end
    if from.uiMapId == to.uiMapId then
        return 1 + math.sqrt((to.x - from.x) ^ 2 + (to.y - from.y) ^ 2) * 3
    end
    local y = E.Yards(from, to)
    return y and 0.5 + y / 450 or 10
end
function Sim.LegacyScore(s, f)
    local inLog = s.log[f.questId]
    if inLog and Sim.Complete(s, f.questId) then
        return f.xp / (legacyTravel(s.pos, f.turnIn) + 1)
    end
    local n = #f.objectives
    local minutes = (n == 0 and 2 or 3 + 3 * n) + legacyTravel(s.pos, inLog and (f.objectives[1].locations or {})[1] or f.giver)
    local score = f.xp / minutes
    if (f.level or 0) >= s.level + 3 then score = score * 0.6 end
    if f.tag == "elite" then score = score * 0.3 end
    if f.unlocks and #f.unlocks > 0 then score = score * 1.1 end
    return score
end
function Sim.policies.main(s)
    local best, bestScore
    for _, f in ipairs(s.facts) do
        if not s.completed[f.questId] and eligible(s, f) then
            local sc = Sim.LegacyScore(s, f)
            if not bestScore or sc > bestScore then best, bestScore = f, sc end
        end
    end
    if not best then return false end
    return Sim.Whole(s, best.questId)
end

-- Today's tracker order: steps in this zone first, nearest first; one step at a time.
function Sim.policies.tracker(s)
    local best, bestKey
    local function consider(dest, act)
        if not dest then return end
        local away = (s.pos and dest.uiMapId == s.pos.uiMapId) and 0 or 1
        local y = E.Yards(s.pos, dest) or 1e9
        local key = away * 1e9 + y
        if not bestKey or key < bestKey then best, bestKey = act, key end
    end
    for _, f in ipairs(s.facts) do
        local id = f.questId
        if s.log[id] then
            if Sim.Complete(s, id) then
                consider(f.turnIn, function() return Sim.TurnIn(s, { id }) end)
            else
                for i, o in ipairs(f.objectives) do
                    if o.count and s.log[id].have[i] < o.count - 1e-6 then
                        consider(E.SiteOf(o, s.pos), function() return Sim.Work(s, id, i) end)
                    end
                end
            end
        elseif not s.completed[id] and eligible(s, f) then
            consider(f.giver, function() return Sim.Pickup(s, { id }) end)
        end
    end
    if not best then return false end
    return best()
end

-- Single-quest estimate ranking: the best eligible quest by its own estimate (E.Quest, guide
-- favor weight included), done whole, one at a time. No bundles and no guide sequence.
function Sim.policies.single(s)
    local input = Sim.Input(s)
    local ctx = Opt.Context(input)
    local best, bestRate
    for _, f in ipairs(s.facts) do
        if not s.completed[f.questId] and eligible(s, f) then
            local sc = E.Quest(f, ctx)
            if not bestRate or sc.xpPerMin > bestRate then best, bestRate = f, sc.xpPerMin end
        end
    end
    if not best then return false end
    return Sim.Whole(s, best.questId)
end

-- Mob farming: the best level-appropriate spot from the quest data, travel included.
function Sim.policies.farm(s)
    local input = Sim.Input(s)
    local ctx = Opt.Context(input)
    local spots = Opt.FarmSpots(input, ctx)
    Sim.Farm(s, spots[1] and spots[1].location, Sim.FARM_STEP, spots[1] and spots[1].mobLevel)
    return true
end

-- The hour mark (OPTIMIZER.md 12.1: time from execution speeds, XP from game data). Quests
-- worked on during the hour are finished after it: their remaining objectives (nearest first),
-- the travel and the turn-ins are charged at simulated speed, and their XP is credited at
-- turn-in, so a loop's turn-ins landing just after the hour neither earn XP for free nor go
-- unpaid. Quests picked up but not started are dropped with their pickup time spent. The rate is
-- all XP over all minutes, the finish included, the same for every policy.
local function started(s, id)
    local q, before = s.log[id], s.startHave[id] or {}
    for i, h in ipairs(q.have) do if h > (before[i] or 0) + 1e-6 then return true end end
    return false
end
function Sim.Finish(s)
    local guard = 0
    while guard < 100 do
        guard = guard + 1
        local best, bestD
        for id in pairs(s.log) do
            if started(s, id) then
                local f = s.byId[id]
                if Sim.Complete(s, id) then
                    local d = E.Leg(s.pos, f.turnIn)
                    if not bestD or d < bestD then best, bestD = function() return Sim.TurnIn(s, { id }) end, d end
                else
                    for i, o in ipairs(f.objectives) do
                        if o.count and s.log[id].have[i] < o.count - 1e-6 then
                            local d = E.Leg(s.pos, E.SiteOf(o, s.pos) or s.pos)
                            if not bestD or d < bestD then best, bestD = function() return Sim.Work(s, id, i) end, d end
                        end
                    end
                end
            end
        end
        if not best or not best() then break end
    end
end

-- Runs one policy from a start state for an hour, then finishes. Returns XP per hour and the run.
function Sim.Run(start, policy)
    local s = Sim.New(start)
    local fn = Sim.policies[policy]
    local guard, idle = 0, 0
    while s.t < Sim.HORIZON and guard < Sim.GUARD do
        guard = guard + 1
        local t0 = s.t
        local did = fn(s)
        if not did or s.t <= t0 then
            idle = idle + 1
            if idle >= 2 then Sim.Farm(s, nil, Sim.FARM_STEP) idle = 0 end
        else
            idle = 0
        end
    end
    s.hourXp, s.hourT = s.gained, s.t
    Sim.Finish(s)
    return s.t > 0 and s.gained / s.t * 60 or 0, s
end

Sim.POLICIES = { "engine", "main", "tracker", "single", "farm" }

-- A perturbed true world for a start state, from a seed: each objective's speed 0.7-1.3 times
-- the model, a travel factor per zone (0.85-1.3), a mob density per target (0.6-1.4) and a
-- farming speed (0.8-1.25). The engine never sees it.
function Sim.Truth(world, seed)
    local s = seed
    local function rnd()
        s = (s * 1103515245 + 12345) % 2147483648
        return s / 2147483648
    end
    local t = { speed = {}, travel = {}, density = {}, farm = 0.8 + rnd() * 0.45 }
    local ids = {}
    for id in pairs(world.zones) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do t.travel[id] = 0.85 + rnd() * 0.45 end
    for _, f in ipairs(world.quests) do
        for i, o in ipairs(f.objectives) do
            t.speed[f.questId .. ":" .. i] = 0.7 + rnd() * 0.6
            local target = o.targetIds and o.targetIds[1]
            if target and not t.density[target] then t.density[target] = 0.6 + rnd() * 0.8 end
        end
    end
    return t
end

-- Builds a start state from a fixture entry.
function Sim.Start(W, entry)
    local world, state, cells, favor, rules = entry.build()
    return { name = entry.name, world = world, state = state, cells = cells, favor = favor or {}, rules = rules }
end

-- The start state plus copies starting from shifted spots in the same zone.
Sim.SHIFTS = { { 0, 0 }, { 0.2, -0.15 }, { -0.2, 0.15 } }
function Sim.Spots(W, start)
    local out = {}
    local pos = start.state.pos
    local zone = start.world.zones[pos.uiMapId]
    for _, d in ipairs(Sim.SHIFTS) do
        local copy = {}
        for k, v in pairs(start) do copy[k] = v end
        local st = {}
        for k, v in pairs(start.state) do st[k] = v end
        st.pos = W.Spot(zone, math.max(0.02, math.min(0.98, pos.x + d[1])), math.max(0.02, math.min(0.98, pos.y + d[2])))
        copy.state = st
        out[#out + 1] = copy
    end
    return out
end

-- Replays every policy on every state. Returns rows { name, engine, main, tracker, single, farm,
-- predicted, simulated }. perturbed: each start runs in its own true world (Sim.Truth).
function Sim.All(W, states, short, perturbed)
    local rows = {}
    for _, entry in ipairs(states) do
        if not short or entry.short then
            local start = Sim.Start(W, entry)
            local row = { name = entry.name }
            -- Each state starts from its own spot and from shifted spots nearby (SHIFTS); the rate
            -- is the mean over them, so one lucky or unlucky hour does not decide a state.
            local starts = Sim.Spots(W, start)
            if perturbed then
                for k, st in ipairs(starts) do st.truth = Sim.Truth(start.world, 7919 * k + #entry.name) end
            end
            for _, p in ipairs(Sim.POLICIES) do
                local sum = 0
                for _, st in ipairs(starts) do sum = sum + Sim.Run(st, p) end
                row[p] = sum / #starts
            end
            -- Timing check on the first plan: predicted minutes of the top bundle against the
            -- minutes the simulated player took to do it.
            local s = Sim.New(start)
            local plan = Opt.Compute(Sim.Input(s))
            local b = plan.bundles[1]
            if b then
                local t0 = s.t
                for _, st in ipairs(b.stops) do
                    if st.type == "pickup" then Sim.Pickup(s, st.questIds)
                    elseif st.type == "turnin" then Sim.TurnIn(s, st.questIds)
                    else
                        for _, id in ipairs(st.questIds) do
                            for i in ipairs(s.byId[id].objectives) do Sim.Work(s, id, i) end
                        end
                    end
                end
                row.predicted, row.simulated = b.minutes, s.t - t0
            end
            rows[#rows + 1] = row
        end
    end
    return rows
end

-- The ship gate (5.4): at least 2% faster than the engine on main across the set, no state more
-- than 5% slower than it, and ahead of all three baselines on every state. A tie within TIE counts
-- as not under: where farming is the best use of the hour the engine farms, and so equals the
-- farming baseline.
Sim.GATE = { faster = 0.02, slower = 0.05, tie = 0.005 }
function Sim.Gate(rows)
    local eng, main = 0, 0
    local fails = {}
    for _, r in ipairs(rows) do
        eng, main = eng + r.engine, main + r.main
        if r.engine < r.main * (1 - Sim.GATE.slower) then
            fails[#fails + 1] = string.format("%s: %.1f%% slower than the engine on main", r.name, (1 - r.engine / r.main) * 100)
        end
        for _, b in ipairs({ "tracker", "single", "farm" }) do
            if r.engine < r[b] * (1 - Sim.GATE.tie) then
                fails[#fails + 1] = string.format("%s: under the %s baseline (%d vs %d XP/hr)", r.name, b, r.engine, r[b])
            end
        end
    end
    local gain = main > 0 and eng / main - 1 or 0
    if gain < Sim.GATE.faster then
        fails[#fails + 1] = string.format("set: %.1f%% faster than the engine on main, under %d%%", gain * 100, Sim.GATE.faster * 100)
    end
    return #fails == 0, fails, gain
end

return Sim
