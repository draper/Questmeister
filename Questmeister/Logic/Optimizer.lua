-- Logic/Optimizer.lua: runs the engine on the bus (OPTIMIZER.md 11; ARCHITECTURE.md 3). Pure Lua 5.1.
-- Every plan is built from the current state only: quest log and progress, level and XP, position,
-- completed quests, rules, speeds and guide favor. Nothing carries over from an earlier plan, so a
-- skipped, abandoned or out-of-order quest is an ordinary state. The engine is gated by the setting
-- optimizerEngine (on by default): while off, the tracker keeps today's order and only /qm plan runs
-- it. Timers come from the bus scheduler.
local _, QM = ...
local Logic = QM.Logic or {}
QM.Logic = Logic

local Opt = {
    CANDIDATES = 40,       -- nearest eligible quests scored (settled)
    FACTS = 60,            -- nearest quests read before the rules
    DEBOUNCE = 2,          -- seconds that triggers are grouped
    FAR_YARDS = 300,       -- replan when this far from the next planned stop
    FAR_SECS = 30,         -- at most one far replan this often
    ADVICE_SECS = 300,     -- quest gap advice re-scored every 5 minutes of play
    BAND = 2,              -- level band: level - 2 .. level + 2 (5 levels wide)
    STABLE = 0.10,         -- a new plan replaces the committed bundle only when this much better
    SLICE_QUESTS = 4,      -- quest estimates per slice; bundle growth pauses once per added quest
    tokens = {}, plan = nil, records = {}, skippedZones = 0, runs = 0,
}
Logic.Optimizer = Opt

local L = Logic   -- module tables resolve at call time

local function set(list)
    local out = {}
    for _, id in ipairs(list or {}) do out[id] = true end
    return out
end

-- ------------------------------------------------------------------ one plan from one state

-- The Estimate context from a gathered state.
function Opt.Context(input, level)
    local p = input.player or {}
    local cells = L.Learn.Cells(input.cells)
    local inLog, complete, progress = {}, {}, {}
    for _, q in ipairs(p.questLog or {}) do
        inLog[q.id] = true
        if q.complete then complete[q.id] = true end
        if type(q.progress) == "table" then
            local have = {}
            for i, o in ipairs(q.progress) do
                local k = type(o) == "table" and tonumber(o["in" .. "dex"]) or i
                have[k] = type(o) == "table" and tonumber(o.have) or tonumber(o) or 0
            end
            progress[q.id] = have
        end
    end
    local favor = {}
    for _, row in ipairs(input.favor or {}) do favor[row.questId] = row end
    local facts = {}
    for _, f in ipairs(input.facts or {}) do facts[f.questId] = f end
    local legs = {}
    for _, c in ipairs(input.candidates or {}) do
        -- A flat other-continent charge is not a route: the estimator takes the boat instead.
        if type(c.minutes) == "number" and c.how ~= "other continent" then legs[c.questId] = c.minutes end
    end
    local lv = level or p.level or 1
    local map = input.uiMapId or (p.position and p.position.uiMapId)
    local ctx = {
        level = lv, xp = level and 0 or p.xp, xpMax = level and L.Estimate.LEVEL_XP[lv] or p.xpMax,
        rested = p.rested or 0, position = p.position, uiMapId = map, cells = cells,
        who = { char = p.key, talents = p.talents, class = p.class },
        favor = favor, favorActive = (input.favorActive == true or input.favorSource == "private"
            or input.favorSource == "public-rows"), progress = progress, inLog = inLog, complete = complete,
        completed = p.completed or {}, hidden = set(p.hidden), facts = facts, bags = p.bagItems,
        rules = L.Rules.Merge(input.rules), legMinutes = legs,
        crossings = p.crossings,
    }
    local factors = {}
    ctx.travelFactor = function(uiMapId)
        local key = uiMapId or 0
        if not factors[key] then factors[key] = L.Learn.Travel(cells, uiMapId).value end
        return factors[key]
    end
    ctx.legCache = {}
    ctx.deathRate = L.Learn.Deaths(cells, map, lv).value
    return ctx
end

-- Farm spots: level-appropriate targets of the quest data in hand (2 below to 1 above, not gray,
-- not elite), each with its XP per minute and the leg to it.
function Opt.FarmSpots(input, ctx)
    local spots, seen = {}, {}
    local E = L.Estimate
    local lv = ctx.level
    for _, f in ipairs(input.facts or {}) do
        for _, o in ipairs(f.objectives or {}) do
            local M = o.mobLevelMin and o.mobLevelMax and (o.mobLevelMin + o.mobLevelMax) / 2 or o.mobLevelMin
            local key = o.targetIds and o.targetIds[1]
            if M and key and not seen[key] and not o.elite and M >= lv - 2 and M <= lv + 1
               and M > E.GrayLevel(lv) and (o.type == "monster" or o.type == "killcredit" or o.type == "item") then
                seen[key] = true
                local loc = E.SiteOf(o, ctx.position)
                if loc then
                    local rate = E.FarmRate(M, false, ctx, o)
                    local leg, how = E.Leg(ctx.position, loc, ctx)
                    spots[#spots + 1] = { target = key, mobLevel = M, rate = rate, location = loc, legMin = leg, how = how,
                                          name = o.text, where = input.zoneNames and loc and input.zoneNames[loc.uiMapId],
                                          here = loc.uiMapId == ctx.uiMapId }
                end
            end
        end
    end
    table.sort(spots, function(a, b) return a.rate > b.rate end)
    return spots
end

-- Capital cities and their maps: no farmable mobs there, so the baseline comes from a real
-- farm spot elsewhere.
Opt.CITY_MAPS = { [1453] = true, [1454] = true, [1455] = true, [1456] = true, [1457] = true, [1458] = true }

-- The mob-farming baseline (6.9): the best spot in the current zone, unless that zone is a
-- capital city. With no spot here, the best nearby spot, its rate counted over the travel there
-- (one hour of farming plus the trip), so a distant spot is not credited as if it were here.
-- With no known spot at all, a level-appropriate mob one level below.
function Opt.Baseline(spots, ctx)
    local city = ctx.uiMapId and Opt.CITY_MAPS[ctx.uiMapId] or false
    if not city then
        for _, s in ipairs(spots) do
            if s.here and not (s.location and Opt.CITY_MAPS[s.location.uiMapId]) then return s.rate, s, true end
        end
    end
    local best, bestEff
    for _, s in ipairs(spots) do
        if s.rate and s.rate > 0 and not (s.location and Opt.CITY_MAPS[s.location.uiMapId]) then
            local leg = type(s.legMin) == "number" and math.max(0, s.legMin) or 0
            local eff = s.rate * 60 / (60 + leg)
            if not bestEff or eff > bestEff then best, bestEff = s, eff end
        end
    end
    if best then return bestEff, best, false end
    local rate = L.Estimate.FarmRate(ctx.level - 1, false, ctx)
    return rate, nil, false
end

-- Scores the quests at one level: QuestScores by id (rules passed, danger not yet applied).
local function scoreAll(list, ctx)
    local out = {}
    for i, f in ipairs(list) do
        if i % Opt.SLICE_QUESTS == 0 then L.Pause() end
        local s = L.Estimate.Quest(f, ctx)
        s.facts = f
        out[f.questId] = s
    end
    return out
end

-- Stability (11.7): the committed bundle, re-scored from the current state with the members still
-- open, stays first unless the new top bundle is at least STABLE better. Returns the bundle list.
function Opt.Keep(bundles, scored, committed, ctx)
    if not (committed and #committed > 0 and bundles[1]) then return bundles end
    local byId = {}
    for _, s in ipairs(scored) do byId[s.questId] = s end
    local members = {}
    for _, id in ipairs(committed) do if byId[id] then members[#members + 1] = byId[id] end end
    if #members == 0 then return bundles end
    local kept = L.Bundles.Score(members, ctx)
    if kept == bundles[1] then return bundles end
    if bundles[1].xpPerMin >= kept.xpPerMin * (1 + Opt.STABLE) then return bundles end
    kept = L.Bundles.Copy(kept)
    kept.kept = true
    local out, taken = { kept }, {}
    for _, m in ipairs(members) do taken[m.questId] = true end
    for _, b in ipairs(bundles) do
        local overlap = false
        for _, id in ipairs(b.questIds) do if taken[id] then overlap = true end end
        if not overlap then out[#out + 1] = b end
    end
    for i, b in ipairs(out) do
        if b.id ~= "b:" .. i then
            out[i] = L.Bundles.Copy(b)
            out[i].id = "b:" .. i
        end
    end
    return out
end

-- One full plan from a gathered state. input = { player, candidates, facts, cells, favor, rules,
-- trigger, now, zoneNames?, committed? (the committed bundle's quest IDs) }.
function Opt.Compute(input)
    local ctx = Opt.Context(input)
    local rules = ctx.rules
    local byId = ctx.facts
    -- Candidates: logged quests first, then the nearest pickups, then the rules.
    local cands, seen = {}, {}
    for id in pairs(ctx.inLog) do
        if byId[id] then cands[#cands + 1] = { questId = id, minutes = -1 } seen[id] = true end
    end
    for _, c in ipairs(input.candidates or {}) do
        if not seen[c.questId] and byId[c.questId] then
            seen[c.questId] = true
            cands[#cands + 1] = { questId = c.questId, minutes = c.minutes or L.Estimate.UNKNOWN_LEG }
        end
    end
    table.sort(cands, function(a, b)
        if a.minutes ~= b.minutes then return a.minutes < b.minutes end
        return a.questId < b.questId
    end)
    local eligible, filtered = {}, {}
    local state = { level = ctx.level, completed = ctx.completed, inLog = ctx.inLog, hidden = ctx.hidden,
                    bags = ctx.bags }
    for _, c in ipairs(cands) do
        local f = byId[c.questId]
        local ok, rule = L.Rules.Check(f, state, rules)
        if ok and #eligible < Opt.CANDIDATES then eligible[#eligible + 1] = f
        elseif not ok then filtered[#filtered + 1] = { questId = c.questId, rule = rule } end
    end
    -- Follow-ups (OPTIMIZER.md 7.3): a quest that opens once eligible quests are turned in may join
    -- a bundle that holds those quests, its pickup after their turn-ins. Depth 1 only.
    local isEligible, follow = {}, {}
    for _, f in ipairs(eligible) do isEligible[f.questId] = true end
    local doneSoon = {}
    for id in pairs(ctx.completed or {}) do doneSoon[id] = true end
    for id in pairs(isEligible) do doneSoon[id] = true end
    local soonState = { level = ctx.level, completed = doneSoon, inLog = ctx.inLog, hidden = ctx.hidden }
    local heads = {}
    for i, f in ipairs(eligible) do heads[i] = f end
    for _, f in ipairs(heads) do
        for _, u in ipairs(f.unlocks or {}) do
            local fu = byId[u]
            if fu and not isEligible[u] and not follow[u] and not ctx.inLog[u]
               and not (ctx.completed and ctx.completed[u]) and L.Rules.Check(fu, soonState, rules) then
                local after = {}
                for _, pre in ipairs(fu.prereqsAll or { f.questId }) do
                    if not (ctx.completed and ctx.completed[pre]) then after[#after + 1] = pre end
                end
                follow[u] = after
                eligible[#eligible + 1] = fu
            end
        end
    end
    if next(follow) then
        local kept = {}
        for _, x in ipairs(filtered) do if not follow[x.questId] then kept[#kept + 1] = x end end
        filtered = kept
    end
    local estimated = scoreAll(eligible, ctx)
    for u, after in pairs(follow) do estimated[u].after = after end
    local scored = {}
    for _, f in ipairs(eligible) do
        local s = estimated[f.questId]
        if not s.complete and L.Rules.Danger(s.risk.deathsPerHour, rules) then
            filtered[#filtered + 1] = { questId = f.questId, rule = "danger" }
        else
            scored[#scored + 1] = s
        end
    end
    local spots = Opt.FarmSpots(input, ctx)
    local baseline, baseSpot, baseHere = Opt.Baseline(spots, ctx)
    ctx.baseline = baseline
    local bundles = Opt.Keep(L.Bundles.Build(scored, ctx), scored, input.committed, ctx)
    local plan = {
        bundles = bundles, baselineXpPerMin = baseline, baselineSpot = baseSpot, baselineHere = baseHere, level = ctx.level,
        uiMapId = ctx.uiMapId, filtered = filtered, scoredCount = #scored, builtAt = input.now,
    }
    local top = bundles[1]
    plan.xp = top and top.xp or 0
    plan.minutes = top and top.minutes or 0
    plan.xpPerMin = top and top.xpPerMin or 0
    plan.farmTop = (baseline > 0 and (not top or top.xpPerMin < baseline)) or nil
    plan.top = { xpPerHourText = L.Stall.Commas(math.max(plan.xpPerMin, plan.farmTop and baseline or 0) * 60) .. " XP/hr" }

    -- Dry (stall rule 4): quest XP left here is under an hour of farming here.
    local left = 0
    for _, s in ipairs(scored) do
        local g = s.facts.giver
        if s.inLog or (g and g.uiMapId == ctx.uiMapId) then left = left + s.xp.total end
    end
    plan.questXpHere = left
    plan.dry = baseline > 0 and left < baseline * 60 or false

    -- Quest gap (9.5): dungeons left out, options scored over the time to close the gap.
    local low = {}
    for _, s in ipairs(scored) do
        if not s.complete and not L.Stall.TooHigh(s.facts, s, ctx.level, rules) and (s.facts.level or ctx.level) <= ctx.level + 2 then
            low[#low + 1] = s
        end
    end
    -- Built only when the gap check needs it.
    local function lowBundle()
        if #low == 0 then return nil end
        local lb = L.Bundles.Build(low, ctx)[1]
        if not lb then return nil end
        local first = lb.stops[1]
        local where = input.zoneNames and first and first.location and input.zoneNames[first.location.uiMapId]
        return { xp = lb.xp, minutes = lb.minutes - (first and first.legMinutes or 0),
                 tripMin = first and first.legMinutes or 0, questIds = lb.questIds, where = where }
    end
    local farm = spots[1]
    plan.zoneAdvice = L.Stall.Gap({
        facts = input.facts, ctx = ctx, rules = rules, byId = estimated,
        localBest = function(ids)
            local inReach, list = {}, {}
            for _, id in ipairs(ids) do inReach[id] = true end
            for _, s in ipairs(scored) do if inReach[s.questId] then list[#list + 1] = s end end
            return L.Bundles.Build(list, ctx)[1]
        end,
        baseline = { rate = baseline }, farm = baseSpot or farm, farmRate = baseSpot and baseline or nil, lowBundle = lowBundle,
        estimateAt = function(level)
            local c2 = Opt.Context(input, level)
            local list = {}
            for _, f in ipairs(input.facts or {}) do
                if L.Rules.Check(f, { level = level, completed = c2.completed, inLog = c2.inLog, hidden = c2.hidden },
                                 L.Rules.Merge({ groupElites = rules.groupElites, soloEliteMax = rules.soloEliteMax,
                                                 grayCutoff = rules.grayCutoff })) then
                    list[#list + 1] = f
                end
            end
            local spots2 = Opt.FarmSpots(input, c2)
            return scoreAll(list, c2), (Opt.Baseline(spots2, c2))
        end,
    })
    -- Picks: only bundles that are at least as good as farming here. A bundle under the farming
    -- rate is never offered, not even as the least-bad local option.
    plan.picks = {}
    for _, b in ipairs(bundles) do
        if not (baseline > 0 and b.xpPerMin < baseline) then plan.picks[#plan.picks + 1] = b end
    end
    plan.rulesFarming = rules.mobFarming
    -- Quests the rules left out (gray, and the other rules) are sunk below every other tracker
    -- row while the engine is on, even when no pick beats farming.
    plan.sunk = {}
    for _, x in ipairs(filtered) do plan.sunk[#plan.sunk + 1] = x.questId end
    plan.steps = L.Explain.Steps(plan)
    Opt.HubFirst(plan, scored, ctx)
    plan.scores = estimated
    plan.order = {}
    for _, st in ipairs(plan.steps) do plan.order[#plan.order + 1] = st.questId end
    Opt.lastPlan = plan
    Opt.lastCtx = ctx
    return plan
end

-- Single source of XP/min for one quest: returns the latest optimizer plan's score when present,
-- otherwise scores the quest under the latest optimizer context (learned cells, favor, rested,
-- travel factor, death rate and candidate leg minutes).
function Opt.QuestRate(questId, legMinutes, facts)
    local plan = Opt.lastPlan
    local s = plan and plan.scores and plan.scores[questId]
    if type(s) == "table" and type(s.xpPerMin) == "number" and s.xpPerMin > 0 then
        if not legMinutes or s.inLog then
            return s.xpPerMin, s
        end
    end
    local base = Opt.lastCtx
    if not (base and type(facts) == "table") then return nil, nil end
    local c = {}
    for k, v in pairs(base) do c[k] = v end
    c.legCache = {}
    c.chainCache = {}
    if legMinutes then
        local lm = {}
        for k, v in pairs(base.legMinutes or {}) do lm[k] = v end
        lm[questId] = legMinutes
        c.legMinutes = lm
    end
    if not (c.facts and c.facts[questId]) then
        local fm = {}
        for k, v in pairs(base.facts or {}) do fm[k] = v end
        fm[questId] = facts
        c.facts = fm
    end
    local score = L.Estimate.Quest(facts, c)
    if type(score) == "table" and type(score.xpPerMin) == "number" and score.xpPerMin > 0 then
        return score.xpPerMin, score
    end
    return nil, score
end

-- Hub pickup-first (0.2.7.44). Bundles are ranked and listed one after another, so the steps of the
-- first bundle, its objectives included, came before the pickups of later bundles even when those
-- pickups were at the hub the player stands at. While the player stands at a hub (a giver or
-- turn-in within Bundles.SITE_YARDS), every turn-in due there comes first, then every pickup there
-- of a quest in the plan's bundles, before any objective or travel away from the hub.
function Opt.HubFirst(plan, scored, ctx)
    local E = L.Estimate
    local pos = ctx.position
    if not pos then return end
    local function atHub(spot)
        if not spot then return false end
        local y = E.Yards(pos, spot)
        if y then return y <= L.Bundles.SITE_YARDS end
        if spot.uiMapId and spot.uiMapId == pos.uiMapId and spot.x and pos.x then
            return math.sqrt((spot.x - pos.x) ^ 2 + (spot.y - pos.y) ^ 2) <= L.Bundles.SITE_MAP
        end
        return false
    end
    local planned = {}
    -- Only the picks: bundles that beat farming. With no pick, nothing at the hub is promoted.
    for _, b in ipairs(plan.picks or {}) do
        for _, m in ipairs(b.members or {}) do planned[m.questId] = true end
    end
    local turns, picks = {}, {}
    for _, s in ipairs(scored) do
        local f = s.facts
        if planned[s.questId] and f then
            if s.inLog and s.complete and atHub(f.turnIn) then turns[#turns + 1] = s
            elseif not s.inLog and not (s.after and #s.after > 0) and atHub(f.giver) then picks[#picks + 1] = s end
        end
    end
    if #turns == 0 and #picks == 0 then return end
    local front, seen = {}, {}
    local function add(s, stopType, n, m)
        if seen[s.questId] then return end
        seen[s.questId] = true
        front[#front + 1] = { n = 0, questId = s.questId, stop = stopType, hub = { n = n, m = m },
                             name = s.facts.name }
    end
    for i, s in ipairs(turns) do add(s, "turnin", i, #turns) end
    for i, s in ipairs(picks) do add(s, "pickup", i, #picks) end
    local steps = {}
    for _, st in ipairs(front) do steps[#steps + 1] = st end
    for _, st in ipairs(plan.steps or {}) do
        if not seen[st.questId] then steps[#steps + 1] = st end
    end
    for i, st in ipairs(steps) do st.n = i end
    plan.steps = steps
    plan.hub = { turnins = #turns, pickups = #picks }
end

-- ------------------------------------------------------------------ the bus

local function on() return L.Settings and L.Settings.Get("optimizerEngine") == true end

-- Reads the state from Data through the bus.
function Opt.Gather(port)
    local ask = L.Ask
    local ps = ask(port, "PlayerStateRead", "PlayerStateLoaded", {})
    if ps.ok == false then return nil, ps.error end
    local cl = ask(port, "QuestCandidatesRead", "QuestCandidatesLoaded", { max = Opt.FACTS })
    local cands = cl.ok ~= false and cl.candidates or {}
    table.sort(cands, function(a, b) return (a.minutes or 99) < (b.minutes or 99) end)
    local ids, want = {}, {}
    local function want1(id) if id and not want[id] then want[id] = true ids[#ids + 1] = id end end
    for _, q in ipairs(ps.questLog or {}) do want1(q.id) end
    for i, c in ipairs(cands) do if i <= Opt.FACTS then want1(c.questId) end end
    local fl = ask(port, "QuestFactsRead", "QuestFactsLoaded", { questIds = ids })
    local facts = fl.ok ~= false and fl.facts or {}
    local more = {}
    for _, f in ipairs(facts) do
        for _, u in ipairs(f.unlocks or {}) do if not want[u] then want[u] = true more[#more + 1] = u end end
    end
    if #more > 0 then
        local extra = ask(port, "QuestFactsRead", "QuestFactsLoaded", { questIds = more })
        for _, f in ipairs(extra.ok ~= false and extra.facts or {}) do facts[#facts + 1] = f end
    end
    local rates = ask(port, "RatesRead", "RatesLoaded", {})
    -- Depth-1 follow-ups (more) need their own guide favor rows too, or they default to absent.
    local favorIds = {}
    for _, id in ipairs(ids) do favorIds[#favorIds + 1] = id end
    for _, id in ipairs(more) do favorIds[#favorIds + 1] = id end
    local favor = ask(port, "GuidePicksRead", "GuidePicksLoaded", { questIds = favorIds })
    local names = {}
    for _, c in ipairs(cands) do if c.uiMapId and c.zone then names[c.uiMapId] = c.zone end end
    return { player = ps, candidates = cands, facts = facts, cells = rates.ok ~= false and rates.cells or {},
             favor = favor.ok ~= false and favor.rows or {}, favorSource = favor.ok ~= false and favor.source or nil, uiMapId = cl.uiMapId, zoneNames = names,
             rules = Opt.rules, now = ps.at }
end

local function notice(topic, lines)
    Opt.port.Publish("NoticeRaised", { topic = topic, lines = lines, text = lines[1] })
end

-- Builds a plan now and hands it on. Returns the plan. sliced: called inside the slicing
-- coroutine, so errors surface through coroutine.resume (a pcall here would block the pauses).
function Opt.Run(trigger, sliced)
    local port = Opt.port
    if not port then return nil end
    local input = Opt.Gather(port)
    if not input then return nil end
    input.trigger = trigger
    input.committed = Opt.committed
    local ok, plan
    if sliced then ok, plan = true, Opt.Compute(input) else ok, plan = pcall(Opt.Compute, input) end
    if not ok then
        Opt.lastError = plan
        return nil
    end
    Opt.runs = Opt.runs + 1
    Opt.plan, Opt.planAt = plan, Opt.watch and Opt.watch.active or 0
    Opt.committed = plan.bundles[1] and plan.bundles[1].questIds or nil
    local rec = L.Explain.Record(plan, input)
    Opt.records[#Opt.records + 1] = rec
    while #Opt.records > L.Explain.KEEP do table.remove(Opt.records, 1) end
    if Opt.watch then
        L.Stall.Plan(Opt.watch, plan.xpPerMin)
        L.Stall.SetDry(Opt.watch, plan.dry)
    end
    Opt.RecordPlan(plan)
    if on() and L.Audit then
        Opt.AuditPlan(input, plan)
    end
    if on() then
        port.Publish("QuestListPlanned", { source = "engine", questIds = plan.order, steps = plan.steps, top = plan.top,
                                           sunk = plan.sunk })
        local adv = plan.zoneAdvice
        local key = adv and (adv.action .. ":" .. tostring(adv.targetLevel)) or nil
        if key and key ~= Opt.adviceKey then
            notice("advice", { adv.text })
        elseif not key and Opt.adviceKey then
            notice("advice", { "Quest gap closed: the quests here fit your level again." })
        end
        Opt.adviceKey = key
    end
    return plan
end

-- Runs a plan in slices, one per frame through the bus scheduler (ARCHITECTURE.md 3: about 1.5 ms
-- of work per slice, a fresh plan well under 1.5 s). Logic.Pause yields only inside this coroutine.
function Opt.RunSliced(trigger, done)
    local sched = QM.Bus.scheduler
    local co = coroutine.create(function() return Opt.Run(trigger, true) end)
    Opt.co = co
    L.Pause = function() if coroutine.running() == co then coroutine.yield() end end
    local function step()
        local ok, err = coroutine.resume(co)
        if coroutine.status(co) ~= "dead" then return true end
        Opt.co = nil
        L.Pause = function() end
        if not ok then Opt.lastError = err end
        if done then done() end
        return false
    end
    if sched.work then
        sched.work(step)
    else
        local function frame() if step() then sched.after(0, frame) end end
        frame()
    end
end

-- Groups triggers within DEBOUNCE seconds, then plans in slices; runs at once when no scheduler
-- is set (tests). A trigger that comes while a plan is running starts one more plan after it.
function Opt.Trigger(reason)
    if not on() then return end
    local sched = QM.Bus.scheduler
    if not sched then return Opt.Run(reason) end
    Opt.pending = reason
    if Opt.waiting then return end
    Opt.waiting = true
    sched.after(Opt.DEBOUNCE, function()
        local function go()
            local why = Opt.pending
            Opt.pending = nil
            Opt.RunSliced(why, function()
                if Opt.pending then go() else Opt.waiting = false end
            end)
        end
        go()
    end)
end

-- Zone entry rescores only when the zone's quest level range overlaps the level band.
function Opt.ZoneInBand(ev, level)
    if not (ev and ev.zoneMin and ev.zoneMax) then return true end
    level = level or ev.level
    if not level then return true end
    return ev.zoneMax >= level - Opt.BAND and ev.zoneMin <= level + Opt.BAND
end

local REPLAN = { accept = "QuestAccepted", turnin = "QuestTurnedIn", abandon = "QuestRemoved", level = "PlayerChanged",
                 death = "PlayerDied" }

local function farFromNext(ev)
    local plan = Opt.plan
    local st = plan and plan.bundles and plan.bundles[1] and plan.bundles[1].stops[1]
    if not (st and st.location and ev.uiMapId and ev.x and ev.y) then return false end
    local here = { uiMapId = ev.uiMapId, x = ev.x, y = ev.y, world = ev.world }
    local y = L.Estimate.Yards(here, st.location)
    if not y and st.location.uiMapId == ev.uiMapId and st.location.x then
        y = math.sqrt((st.location.x - ev.x) ^ 2 + (st.location.y - ev.y) ^ 2) * 3000
    end
    return y ~= nil and y > Opt.FAR_YARDS
end

function Opt.Stop()
    for _, t in ipairs(Opt.tokens) do QM.Bus.Unsubscribe(t) end
    Opt.tokens = {}
end

-- Audit (measurement only): predictions of the picks, and outcomes from accept and turn-in.
function Opt.AuditLoad()
    if Opt.audit or not Opt.port or not L.Audit then return end
    local got = L.Ask(Opt.port, "AuditRead", "AuditLoaded", {})
    Opt.audit = L.Audit.New()
    if type(got) == "table" and type(got.chars) == "table" then Opt.audit.chars = got.chars end
end

local function auditSave()
    if Opt.audit and Opt.port then Opt.port.Publish("AuditSave", { chars = Opt.audit.chars }) end
end

-- Automatically records each plan's top pick and time/XP breakdown (always on, no toggle).
function Opt.RecordPlan(plan)
    if not (Opt.port and type(plan) == "table") then return end
    local top = (plan.picks and plan.picks[1]) or (plan.bundles and plan.bundles[1])
    local bd = top and top.breakdown or {}
    local function r2(v) return type(v) == "number" and math.floor(v * 100 + 0.5) / 100 or nil end
    Opt.port.Publish("PlanTelemetrySave", {
        pick = top and top.questIds or {},
        xp = top and math.floor((top.xp or 0) + 0.5) or 0,
        mobXp = math.floor((bd.mobXp or 0) + 0.5),
        minutes = r2(top and top.minutes or 0),
        travelMin = r2(bd.travelMin or 0),
        objMin = r2(bd.objMin or 0),
        stopsMin = r2(bd.stopMin or 0),
        riskMin = r2(bd.riskMin or 0),
        baseline = r2(plan.baselineXpPerMin or 0),
    })
end

function Opt.AuditPlan(input, plan)
    Opt.AuditLoad()
    if not Opt.audit then return end
    local p = input.player or {}
    Opt.auditKey = p.key or Opt.auditKey
    L.Audit.Plan(Opt.audit, p.key, plan, p.at or input.now or 0, true)
    auditSave()
end

function Opt.AuditEvent(ev)
    Opt.AuditLoad()
    if not Opt.audit then return end
    local key = ev.char or (Opt.plan and Opt.plan.char) or "?"
    if ev.type == "accept" and ev.questId then
        L.Audit.Accept(Opt.audit, key, ev.questId, ev.t)
    elseif ev.type == "turnin" and ev.questId then
        L.Audit.TurnIn(Opt.audit, key, ev.questId, ev.t, ev.xp, on(), ev.loggedInSeconds)
    elseif ev.type == "abandon" and ev.questId then
        L.Audit.Char(Opt.audit, key).open[ev.questId] = nil
    else
        return
    end
    auditSave()
end

function Opt.Start(port)
    Opt.Stop()
    Opt.port = port
    Opt.watch = L.Stall.New(L.Rules.Merge(Opt.rules))
    local function sub(name, fn) Opt.tokens[#Opt.tokens + 1] = port.Subscribe(name, fn) end
    sub("SettingChange", function(s)
        if type(s) ~= "table" or s.key ~= "optimizerEngine" then return end
        if L.Audit then
            Opt.AuditLoad()
            if Opt.audit then
                local c = L.Audit.Char(Opt.audit, Opt.auditKey)
                local last = c.spans[#c.spans]
                if not last or last.on ~= (s.value == true) then
                    c.spans[#c.spans + 1] = { on = s.value == true, at = s.at, xp = 0 }
                end
            end
        end
        if s.value == true then Opt.Trigger("SettingChanged")
        else port.Publish("QuestListPlanned", { source = "engine", questIds = {}, off = true }) end
    end)
    sub("CommandRun", function(cmd)
        if type(cmd) ~= "table" then return end
        if cmd.name == "plan" then
            local id = tonumber(cmd.args)
            local function show(plan)
                if not plan then
                    notice("plan", { "No plan yet: quest data is still loading." })
                elseif id then
                    notice("plan", L.Explain.QuestLines(plan, id))
                else
                    notice("plan", L.Explain.Lines(plan, on(), 3))
                end
            end
            if QM.Bus.scheduler and not Opt.co then
                local before = Opt.runs
                Opt.RunSliced("command", function() show(Opt.runs > before and Opt.plan or nil) end)
            else
                show(Opt.Run("command"))
            end
        elseif cmd.name == "audit" then
            Opt.AuditLoad()
            local key = cmd.char
            if not key then
                local ps = L.Ask(port, "PlayerStateRead", "PlayerStateLoaded", {})
                key = ps and ps.key
            end
            notice("audit", L.Audit.Lines(Opt.audit or L.Audit.New(), key, tonumber(cmd.args), nil))
        elseif cmd.name == "engine" then
            -- Settings owns the value; the plan runs in slices on the scheduler when there is one.
            -- Bare "engine" only reports the state; only "engine on" and "engine off" change it.
            if cmd.args ~= "on" and cmd.args ~= "off" then
                notice("engine", { "optimizer engine " .. (on() and "on: the tracker follows the engine's order"
                    or "off: the tracker keeps today's order") .. " (/qm engine on or /qm engine off to change)" })
                return
            end
            local v = cmd.args == "on"
            L.Settings.Set("optimizerEngine", v, port, cmd.requestId)
            if v then
                if QM.Bus.scheduler and not Opt.co then Opt.RunSliced("SettingChanged")
                else Opt.Trigger("SettingChanged") end
            else
                port.Publish("QuestListPlanned", { source = "engine", questIds = {}, off = true })
            end
        end
    end)
    sub("TelemetryRecorded", function(ev)
        -- Outcomes are recorded whether or not the engine is on, so on and off can be compared.
        if type(ev) == "table" then
            if ev.char then Opt.auditKey = ev.char end
            pcall(Opt.AuditEvent, ev)
        end
        if type(ev) ~= "table" or not on() then return end
        L.Stall.Tick(Opt.watch, ev.t)
        local why = REPLAN[ev.type]
        if why then
            Opt.Trigger(why)
        elseif ev.type == "pos" and on() and farFromNext(ev) and (ev.t or 0) - (Opt.farAt or 0) >= Opt.FAR_SECS then
            Opt.farAt = ev.t
            Opt.Trigger("PlayerMoved")
        elseif on() and Opt.adviceKey and Opt.watch.active - (Opt.planAt or 0) >= Opt.ADVICE_SECS then
            Opt.planAt = Opt.watch.active
            Opt.Trigger("ZoneAdvice")
        end
        Opt.CheckStall()
    end)
    -- Stall bookkeeping only while the engine is on.
    sub("XpGained", function(g)
        if type(g) == "table" and on() then L.Stall.Xp(Opt.watch, g.amount) end
    end)
    sub("XpGained", function(g)
        if type(g) ~= "table" or not L.Audit then return end
        Opt.AuditLoad()
        if not Opt.audit then return end
        L.Audit.Xp(Opt.audit, g.char or Opt.auditKey, g.amount, on())
    end)
    sub("PlayerDied", function() if on() then L.Stall.Death(Opt.watch) end end)
    -- A new flight point changes travel minutes, so the plan is redone.
    sub("TaxiLearned", function() Opt.Trigger("TaxiLearned") end)
    sub("ZoneEntered", function(ev)
        if Opt.ZoneInBand(ev, ev and ev.level or (Opt.plan and Opt.plan.level)) then
            Opt.Trigger("ZoneEntered")
        else
            Opt.skippedZones = Opt.skippedZones + 1
        end
    end)
    return port
end

-- Raises a stall notice and replans when a stall rule fires (engine on only).
function Opt.CheckStall()
    if not on() or not Opt.plan then return end
    local s = L.Stall.Check(Opt.watch)
    if s then
        notice("stall", { "Stall: " .. s.text })
        Opt.Trigger("Stall")
    end
end

-- Audit (in Logic/Optimizer.lua): prediction against outcome, for measurement only (/qm audit). For each plan pick
-- and each completed quest it keeps the predicted XP and minutes beside the XP gained and the
-- minutes from accept (or plan start) to turn-in, per character, capped. Nothing here feeds
-- scoring: quest value and speeds are computed without reading the audit. Pure Lua 5.1.
local Logic = QM.Logic or {}
QM.Logic = Logic

local Audit = { CAP = 200, LAST = 10, WORST = 3 }
Logic.Audit = Audit

local function commas(n) return Logic.Stall.Commas(n) end

function Audit.New()
    return { chars = {} }
end

function Audit.Char(a, key)
    key = key or "?"
    local c = a.chars[key]
    if not c then
        c = { picks = {}, done = {}, open = {}, spans = {} }
        a.chars[key] = c
    end
    c.picks, c.done, c.open, c.spans = c.picks or {}, c.done or {}, c.open or {}, c.spans or {}
    return c
end

local function cap(list)
    while #list > Audit.CAP do table.remove(list, 1) end
end

-- The predictions of one plan's picks, by quest id.
function Audit.Plan(a, key, plan, at, engineOn)
    local c = Audit.Char(a, key)
    c.pred = c.pred or {}
    for _, b in ipairs(plan.picks or plan.bundles or {}) do
        for _, s in ipairs(b.members or {}) do
            local id = s.questId
            if id and not c.open[id] then
                c.pred[id] = { xp = s.xp and s.xp.total or 0, minutes = s.minutes and s.minutes.total or 0,
                               why = s.confidence and s.confidence.why or {}, at = at, name = s.name }
            end
        end
    end
    -- Engine on/off spans, for XP per hour in each state.
    local last = c.spans[#c.spans]
    if not last or last.on ~= (engineOn == true) then
        c.spans[#c.spans + 1] = { on = engineOn == true, at = at, xp = 0 }
        cap(c.spans)
    end
end

function Audit.Accept(a, key, questId, at)
    local c = Audit.Char(a, key)
    local p = c.pred and c.pred[questId]
    c.open[questId] = { at = at, pred = p }
end

function Audit.Xp(a, key, amount, engineOn)
    local c = Audit.Char(a, key)
    local last = c.spans[#c.spans]
    if not last then
        last = { on = engineOn == true, at = nil, xp = 0 }
        c.spans[#c.spans + 1] = last
    end
    last.xp = last.xp + (amount or 0)
end

-- A turn-in: actual XP and minutes against the prediction, when there was one.
function Audit.TurnIn(a, key, questId, at, xp, engineOn, loggedInSeconds)
    local c = Audit.Char(a, key)
    local o = c.open[questId]
    local p = (o and o.pred) or (c.pred and c.pred[questId])
    local from = o and o.at or (p and p.at)
    local loggedMin = type(loggedInSeconds) == "number" and loggedInSeconds >= 0 and (loggedInSeconds / 60) or nil
    local wallMin = (from and at) and math.max(0, (at - from) / 60) or nil
    local row = { questId = questId, at = at, xp = xp, on = engineOn == true,
                  minutes = loggedMin or wallMin, wallMinutes = wallMin,
                  picked = p ~= nil, name = p and p.name or nil,
                  predXp = p and p.xp or nil, predMin = p and p.minutes or nil,
                  why = p and table.concat(p.why or {}, ", ") or nil }
    c.open[questId] = nil
    c.done[#c.done + 1] = row
    cap(c.done)
    return row
end

local function median(list)
    if #list == 0 then return nil end
    local s = {}
    for i, v in ipairs(list) do s[i] = v end
    table.sort(s)
    local n = #s
    if n % 2 == 1 then return s[(n + 1) / 2] end
    return (s[n / 2] + s[n / 2 + 1]) / 2
end
Audit.Median = median

local function mean(list)
    if #list == 0 then return nil end
    local t = 0
    for _, v in ipairs(list) do t = t + v end
    return t / #list
end

local function pct(actual, pred) return (actual - pred) / pred * 100 end

-- XP per hour with the engine on and off, from the spans' XP over their wall time.
local function rates(c, now)
    local sum = { [true] = { xp = 0, secs = 0 }, [false] = { xp = 0, secs = 0 } }
    for i, sp in ipairs(c.spans) do
        local stop = c.spans[i + 1] and c.spans[i + 1].at or now
        if sp.at and stop and stop > sp.at then
            sum[sp.on].xp = sum[sp.on].xp + sp.xp
            sum[sp.on].secs = sum[sp.on].secs + (stop - sp.at)
        end
    end
    local function r(x) return x.secs >= 600 and x.xp / x.secs * 3600 or nil end
    return r(sum[true]), r(sum[false])
end

function Audit.Lines(a, key, n, now)
    local c = Audit.Char(a, key)
    n = tonumber(n) or Audit.LAST
    local lines = { "Audit (measurement only): " .. #c.done .. " quests turned in recorded." }
    local xe, te, rows = {}, {}, {}
    for _, r in ipairs(c.done) do
        if r.predXp and r.xp and r.predXp > 0 then xe[#xe + 1] = pct(r.xp, r.predXp) end
        if r.predMin and r.minutes and r.predMin > 0 then te[#te + 1] = pct(r.minutes, r.predMin) end
        if r.picked then rows[#rows + 1] = r end
    end
    local function stat(name, list)
        if #list == 0 then return name .. ": no compared quests yet." end
        return string.format("%s error: median %+.0f%%, mean %+.0f%% (%d quests; + means more than predicted)",
            name, median(list), mean(list), #list)
    end
    lines[#lines + 1] = stat("XP", xe)
    lines[#lines + 1] = stat("Time", te)
    lines[#lines + 1] = "Last " .. math.min(n, #c.done) .. ":"
    for i = math.max(1, #c.done - n + 1), #c.done do
        local r = c.done[i]
        lines[#lines + 1] = string.format("  %s: XP %s predicted, %s gained; time %s predicted, %s taken",
            r.name or ("Quest " .. tostring(r.questId)),
            r.predXp and commas(r.predXp) or "?", r.xp and commas(r.xp) or "?",
            r.predMin and (math.floor(r.predMin + 0.5) .. " min") or "?",
            r.minutes and (math.floor(r.minutes + 0.5) .. " min") or "?")
    end
    local worst = {}
    for _, r in ipairs(rows) do
        local e = 0
        if r.predXp and r.xp and r.predXp > 0 then e = math.abs(pct(r.xp, r.predXp)) end
        if r.predMin and r.minutes and r.predMin > 0 then e = math.max(e, math.abs(pct(r.minutes, r.predMin))) end
        worst[#worst + 1] = { r = r, e = e }
    end
    table.sort(worst, function(x, y) return x.e > y.e end)
    if #worst > 0 then
        lines[#lines + 1] = "Worst misses:"
        for i = 1, math.min(Audit.WORST, #worst) do
            local r = worst[i].r
            lines[#lines + 1] = string.format("  %s: off by %.0f%%%s", r.name or ("Quest " .. tostring(r.questId)), worst[i].e,
                (r.why and r.why ~= "") and (" (" .. r.why .. ")") or "")
        end
    end
    local on, off = rates(c, now)
    if on and off then
        lines[#lines + 1] = string.format("XP/hr: engine on %s, engine off %s.", commas(on), commas(off))
    else
        lines[#lines + 1] = "XP/hr engine on vs off: not enough time recorded in both states yet."
    end
    return lines
end
