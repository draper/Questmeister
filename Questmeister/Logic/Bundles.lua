-- Logic/Bundles.lua: the BundleBuilder (OPTIMIZER.md 6.2-6.4, 11; ARCHITECTURE.md 4.2). Pure Lua 5.1.
-- Groups quests into loops: objectives at one place share a site, one visit to an NPC picks up or
-- turns in every quest it serves, and a credit ledger counts each kill once for every objective
-- that wants it. A bundle scores XP(B) / T(B) with travel charged once per loop.
local _, QM = ...
local Logic = QM.Logic or {}
QM.Logic = Logic

-- A slice point: the optimizer sets Logic.Pause to yield while it plans in slices; a no-op otherwise.
Logic.Pause = Logic.Pause or function() end

local Bundles = {
    MAX_QUESTS = 6,          -- quests per bundle
    MAX_BUNDLES = 5,         -- bundles listed per plan
    SEEDS = 4,               -- seeds tried for each bundle
    SLICE = 4,               -- bundle scores between slice points
    NEAR = 12,               -- nearest quests tried as additions to a seed
    GROW = 0.9,              -- an added quest must earn at least this share of the bundle's rate
    IMPROVE_STEPS = 200,     -- bounded improvement (swaps) per plan
    EXPLORE = 0.05,          -- exploration margin (7.5)
    SITE_YARDS = 150,        -- spawns this close share a site
    SITE_MAP = 0.03,         -- the same on one map without world positions (map fraction)
}
Logic.Bundles = Bundles

local E -- Logic.Estimate, bound on first use

local function near(a, b)
    if a == b then return true end
    local y = E.Yards(a, b)
    if y then return y <= Bundles.SITE_YARDS end
    if a.uiMapId and a.uiMapId == b.uiMapId and a.x and b.x then
        return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) <= Bundles.SITE_MAP
    end
    return false
end

local function placeKey(spot)
    if not spot then return nil end
    if spot.actor then return spot.actor end
    return string.format("%s:%.3f:%.3f", tostring(spot.uiMapId), spot.x or 0, spot.y or 0)
end

-- Scores one set of quest scores as a loop. members: list of QuestScores (with .facts).
function Bundles.Score(members, ctx)
    E = E or Logic.Estimate
    -- One score per set of quests per plan: members in quest id order, the result kept on ctx.
    local sorted = {}
    for i, m in ipairs(members) do sorted[i] = m end
    table.sort(sorted, function(a, b) return a.questId < b.questId end)
    local ids = {}
    for i, m in ipairs(sorted) do ids[i] = m.questId end
    local key = table.concat(ids, ",")
    ctx.scoreCache = ctx.scoreCache or {}
    local hit = ctx.scoreCache[key]
    if hit then return hit end
    local b
    if Bundles.Valid(sorted) then b = Bundles.ScoreSet(sorted, ctx)
    else b = { members = sorted, xp = 0, minutes = 1e9, xpPerMin = -1e9, stops = {}, uncertainty = 0,
               breakdown = { travelMin = 0 } } end
    ctx.scoreCache[key] = b
    return b
end

-- A follow-up (s.after) needs every quest it waits on in the same set, and a set never holds two
-- quests that shut each other out.
function Bundles.Valid(members)
    local inSet = {}
    for _, s in ipairs(members) do inSet[s.questId] = true end
    for _, s in ipairs(members) do
        for _, pre in ipairs(s.after or {}) do if not inSet[pre] then return false end end
        for _, x in ipairs(s.facts and s.facts.exclusive or {}) do if inSet[x] then return false end end
    end
    return true
end

function Bundles.ScoreSet(members, ctx)
    local L = ctx.level
    local inSet = {}
    for _, s in ipairs(members) do inSet[s.questId] = true end

    -- Credit ledger: one entry per target (by real NPC id, or same site + level + area);
    -- kills are the largest need across and within quests, not the sum.
    local order = {}
    local extraSec = {}           -- questId -> seconds of work outside the ledger (objects, talks)
    for _, s in ipairs(members) do
        for _, item in ipairs(s.items or {}) do
            if (item.kills or 0) > 0 then
                local t
                for _, cand in ipairs(order) do
                    if E.SameTarget(item, cand) then t = cand break end
                end
                if not t then
                    t = { target = item.target, targetName = item.targetName, kills = 0, sec = 0, mobLevel = item.mobLevel, elite = item.elite,
                          spawnCount = item.spawnCount, site = item.site, needs = {} }
                    order[#order + 1] = t
                end
                if item.kills > t.kills then t.kills, t.sec = item.kills, item.secPerKill or 0 end
                t.needs[#t.needs + 1] = { questId = s.questId, kills = item.kills, item = item }
            else
                extraSec[s.questId] = (extraSec[s.questId] or 0) + (item.seconds or 0)
            end
        end
    end
    local objSec, mobXp, waitSec = {}, 0, 0
    for _, t in ipairs(order) do
        local seconds = t.kills * t.sec
        local S = t.spawnCount
        local wait = 0
        if S and S > 0 and t.kills > S then wait = (t.kills - S) * E.RESPAWN / S end
        waitSec = waitSec + wait
        local sum = 0
        for _, n in ipairs(t.needs) do sum = sum + n.kills end
        for _, n in ipairs(t.needs) do
            objSec[n.questId] = (objSec[n.questId] or 0) + (seconds + wait) * n.kills / sum
        end
        mobXp = mobXp + t.kills * E.MobXp(t.mobLevel, L, t.elite)
    end

    -- Stops: pickups, sites and turn-ins, merged by NPC or by place.
    local stops = {}
    -- Quests each member waits on, directly or through another follow-up in the set.
    local waitsOn = {}
    do
        local afterOf = {}
        for _, s in ipairs(members) do afterOf[s.questId] = s.after end
        local function collect(id, out, depth)
            if depth > #members then return end
            for _, pre in ipairs(afterOf[id] or {}) do
                if not out[pre] then
                    out[pre] = true
                    collect(pre, out, depth + 1)
                end
            end
        end
        for _, s in ipairs(members) do
            local out = {}
            collect(s.questId, out, 0)
            waitsOn[s.questId] = out
        end
    end
    -- A follow-up never shares a stop (site, or a later pickup or turn-in) with a quest it waits
    -- on: the shared stop would wait for the follow-up's pickup, which waits for the earlier
    -- turn-in, which waits for the shared stop.
    local function ordered(st, questId)
        for _, q in ipairs(st.questIds) do
            if q ~= questId and (waitsOn[questId][q] or (waitsOn[q] and waitsOn[q][questId])) then return true end
        end
        return false
    end
    local function stopFor(typ, spot, questId, late)
        if not spot then return nil end
        -- A follow-up's pickup and turn-in come after the first turn-ins, so they never share a
        -- stop with the first pickups and turn-ins.
        local key = typ .. (late and "+" or "") .. ":" .. placeKey(spot)
        for _, st in ipairs(stops) do
            if (st.key == key or (typ == "site" and st.type == "site" and near(st.location, spot)))
               and not ordered(st, questId) then
                st.questIds[#st.questIds + 1] = questId
                return st
            end
        end
        local st = { key = key, type = typ, actor = spot.actor, location = spot, questIds = { questId } }
        stops[#stops + 1] = st
        return st
    end
    local needs = {}                -- stop -> stops that must come first
    local turnOf, pickOf = {}, {}
    for _, s in ipairs(members) do
        local f = s.facts
        local pick = (not s.inLog) and stopFor("pickup", f.giver, s.questId, s.after ~= nil) or nil
        local sites = {}
        local function addSite(loc)
            local st = stopFor("site", loc, s.questId)
            if st then
                sites[#sites + 1] = st
                if pick then needs[st] = needs[st] or {} needs[st][#needs[st] + 1] = pick end
            end
        end
        for _, item in ipairs(s.items or {}) do
            addSite(item.site)
        end
        if not s.complete then
            if type(s.openSites) == "table" and #s.openSites > 0 then
                for _, loc in ipairs(s.openSites) do addSite(loc) end
            elseif #sites == 0 and f and type(f.objectives) == "table" then
                local ref = s.inLog and ctx.position or f.giver or ctx.position
                local have = ctx.progress and ctx.progress[s.questId]
                for i, o in ipairs(f.objectives) do
                    if o.type ~= "reputation" then
                        local k = tonumber(o.n) or i
                        local got = have and tonumber(have[k]) or 0
                        if not (o.count and got >= o.count) then
                            addSite(E.SiteOf(o, ref))
                        end
                    end
                end
            end
        end
        local turn = stopFor("turnin", f.turnIn, s.questId, s.after ~= nil)
        turnOf[s.questId], pickOf[s] = turn, pick
        if turn then
            needs[turn] = needs[turn] or {}
            for _, st in ipairs(sites) do needs[turn][#needs[turn] + 1] = st end
            if pick then needs[turn][#needs[turn] + 1] = pick end
        end
    end

    for _, s in ipairs(members) do
        local pick = pickOf[s]
        for _, pre in ipairs(s.after or {}) do
            if pick and turnOf[pre] and turnOf[pre] ~= pick then
                needs[pick] = needs[pick] or {}
                needs[pick][#needs[pick] + 1] = turnOf[pre]
            end
        end
    end

    -- Order: nearest next stop whose needs are met, from the player's position. The walk is tried
    -- from each stop that can come first, and the one with the least travel is kept.
    local function ready(st, done)
        for _, pre in ipairs(needs[st] or {}) do
            if pre ~= st and not done[pre] then return false end
        end
        return true
    end
    local function leg(at, st)
        if at == ctx.position and st.type == "pickup" and ctx.legMinutes then
            for _, q in ipairs(st.questIds) do
                if ctx.legMinutes[q] then return ctx.legMinutes[q], "routed" end
            end
        end
        return E.Leg(at, st.location, ctx)
    end
    local function walk(first)
        local order, legs, done, at, total, guessed = {}, {}, {}, ctx.position, 0, false
        for n = 1, #stops do
            local best, bestM, bestHow
            if n == 1 and first then
                best = first
                bestM, bestHow = leg(at, first)
            else
                for _, st in ipairs(stops) do
                    if not done[st] and ready(st, done) then
                        local m, how = leg(at, st)
                        if not bestM or m < bestM then best, bestM, bestHow = st, m, how end
                    end
                end
            end
            if not best then break end
            done[best] = true
            order[#order + 1], legs[#legs + 1] = best, bestM
            total = total + bestM
            guessed = guessed or bestHow == "guess" or bestHow == "other"
            at = best.location
        end
        return order, legs, total, guessed
    end
    local route, legs, travel, legGuess = walk(nil)
    local none = {}
    for _, st in ipairs(stops) do
        if st ~= route[1] and ready(st, none) then
            local r2, l2, t2, g2 = walk(st)
            if #r2 == #route and t2 < travel - 1e-9 then route, legs, travel, legGuess = r2, l2, t2, g2 end
        end
    end
    if #route < #stops then
        return { members = members, xp = 0, minutes = 1e9, xpPerMin = -1e9, stops = {}, uncertainty = 0,
                 breakdown = { travelMin = 0 } }
    end
    for i, st in ipairs(route) do
        st.legMinutes = legs[i]
        if st.type == "pickup" then st.minutes = E.PICKUP_FIXED + E.PER_QUEST * #st.questIds
        elseif st.type == "turnin" then st.minutes = E.TURNIN_FIXED + E.PER_QUEST * #st.questIds
        else st.minutes = 0 end
    end
    local stopMin = 0
    for _, st in ipairs(route) do stopMin = stopMin + st.minutes end

    local questXp, chainXp, objMin, riskMin, workMin, spreadW, uncertainty, gWeighted = 0, 0, 0, 0, 0, 0, 0, 0
    local guess, why, formulaMin = legGuess, {}, 0
    for _, s in ipairs(members) do
        questXp = questXp + s.xp.quest
        chainXp = chainXp + E.Chain(s.facts, ctx, inSet)
        local o
        if s.formula then
            o = s.minutes.objective
            formulaMin = formulaMin + o
        else
            o = ((objSec[s.questId] or 0) + (extraSec[s.questId] or 0)) / 60 / (1 - E.WAIT_SHARE)
        end
        local objectiveShare = s.minutes.objective > 0 and math.min(1, o / s.minutes.objective) or 1
        local r = s.minutes.risk * objectiveShare
        local w = (o + r) / s.guide.Gfaded
        objMin, riskMin, workMin = objMin + o, riskMin + r, workMin + w
        gWeighted = gWeighted + s.guide.Gfaded * (o + r)
        spreadW = spreadW + s.confidence.spread * (o + r)
        if s.confidence.guess then
            guess = true
            uncertainty = uncertainty + s.confidence.spread * (o + r)
            for _, x in ipairs(s.confidence.why) do why[x] = true end
        end
    end
    if legGuess then why["routing fallback"] = true end
    local restBonus = math.min(mobXp, ctx.rested or 0)
    local xp = questXp + mobXp + restBonus + chainXp
    local minutes = travel + stopMin + workMin
    local ids = {}
    for _, s in ipairs(members) do ids[#ids + 1] = s.questId end
    local whyList = {}
    for x in pairs(why) do whyList[#whyList + 1] = x end
    table.sort(whyList)
    return {
        questIds = ids, members = members, stops = route,
        xp = xp, minutes = minutes, xpPerMin = minutes > 0 and xp / minutes or 0,
        spread = (objMin + riskMin) > 0 and spreadW / (objMin + riskMin) or 1,
        guess = guess, why = whyList, uncertainty = uncertainty,
        breakdown = { questXp = questXp, mobXp = mobXp + restBonus, chainXp = chainXp, travelMin = travel,
                      objectiveMin = objMin, turninMin = stopMin, riskMin = riskMin, waitMin = waitSec / 60,
                      vendorMin = 0, guideFactor = (objMin + riskMin) > 0 and gWeighted / (objMin + riskMin) or 1,
                      workMin = workMin, baselineXpPerMin = ctx.baseline or 0, sharedKills = #order },
    }
end

local function without(list, x)
    local out = {}
    for _, v in ipairs(list) do if v ~= x then out[#out + 1] = v end end
    return out
end

-- Grows one bundle from a seed: adds the quest with the best marginal rate while it earns at least
-- GROW times the bundle's rate and beats the baseline, within the horizon and the size cap.
-- The NEAR pool quests closest to the seed (giver or turn-in to the seed's giver or turn-in), the
-- seed's in-log quests first; only these are tried as additions.
local function nearPool(seed, pool, ctx)
    E = E or Logic.Estimate
    if #pool <= Bundles.NEAR then return pool end
    local sf = seed.facts
    local anchors = { sf.giver, sf.turnIn }
    local list = {}
    for _, c in ipairs(pool) do
        local d = 1e9
        for _, a in ipairs(anchors) do
            for _, b in ipairs({ c.facts.giver, c.facts.turnIn }) do
                if a and b then
                    local m = E.Leg(a, b, ctx)
                    if m < d then d = m end
                end
            end
        end
        list[#list + 1] = { c = c, d = c.inLog and -1 or d }
    end
    table.sort(list, function(x, y)
        if x.d ~= y.d then return x.d < y.d end
        return x.c.questId < y.c.questId
    end)
    local out = {}
    for i = 1, Bundles.NEAR do out[i] = list[i].c end
    return out
end

local function prereqInBundle(c, members)
    if type(c.after) ~= "table" or #c.after == 0 then return false end
    for _, pre in ipairs(c.after) do
        for _, m in ipairs(members) do
            if m.questId == pre then return true end
        end
    end
    return false
end

local function grow(seed, pool, ctx)
    pool = nearPool(seed, pool, ctx)
    local members = { seed }
    local cur = Bundles.Score(members, ctx)
    local horizon = (ctx.rules and ctx.rules.horizonMin) or 60
    local base = ctx.baseline or 0
    while #members < Bundles.MAX_QUESTS do
        Logic.Pause()
        local best, bestScore, bestMarg, bestChain
        for n, c in ipairs(pool) do
            if n % Bundles.SLICE == 0 then Logic.Pause() end
            local taken = false
            for _, m in ipairs(members) do if m == c then taken = true end end
            if not taken then
                local trial = { unpack(members) }
                trial[#trial + 1] = c
                local b = Bundles.Score(trial, ctx)
                local dXp = b.xp - cur.xp
                if dXp > 0 and b.minutes <= horizon then
                    local dT = b.minutes - cur.minutes
                    local marg = dT > 0.01 and dXp / dT or math.huge
                    local isChain = prereqInBundle(c, members)
                    if (isChain or marg >= cur.xpPerMin * Bundles.GROW) and b.xpPerMin >= base
                       and (not bestMarg or marg > bestMarg) then
                        best, bestScore, bestMarg, bestChain = c, b, marg, isChain
                    end
                end
            end
        end
        if not best then break end
        members[#members + 1] = best
        cur = bestScore
    end
    return cur
end

-- Trip rule (11.5): a member whose removal saves mostly travel stays only if its own XP per minute,
-- travel included, reaches the bundle's average.
local function tripRule(b, ctx)
    local changed = true
    while changed and #b.members > 1 do
        changed = false
        for _, m in ipairs(b.members) do
            local rest = Bundles.Score(without(b.members, m), ctx)
            local dT = b.minutes - rest.minutes
            local dTravel = b.breakdown.travelMin - rest.breakdown.travelMin
            if dT > 0 and dTravel > 0.5 * dT and (b.xp - rest.xp) / dT < b.xpPerMin then
                b = rest
                changed = true
                break
            end
        end
    end
    return b
end

-- Bounded improvement (11.4): swap a member for a quest left out while the rate rises.
local function improve(b, pool, ctx, budget)
    local steps = 0
    local better = true
    while better and steps < budget do
        better = false
        for i = 1, #b.members do
            Logic.Pause()
            for n, c in ipairs(pool) do
                if n % Bundles.SLICE == 0 then Logic.Pause() end
                local inB = false
                for _, m in ipairs(b.members) do if m == c then inB = true end end
                if not inB then
                    steps = steps + 1
                    local trial = { unpack(b.members) }
                    trial[i] = c
                    local t = Bundles.Score(trial, ctx)
                    if t.xpPerMin > b.xpPerMin * 1.0001 and t.minutes <= ((ctx.rules and ctx.rules.horizonMin) or 60) then
                        b, better = t, true
                        break
                    end
                    if steps >= budget then return b, steps end
                end
            end
            if better then break end
        end
    end
    return b, steps
end

-- Ranked bundles from scored candidates (QuestScores with .facts). Returns the list, best first.
function Bundles.Build(scores, ctx)
    local pool = {}
    for _, s in ipairs(scores) do pool[#pool + 1] = s end
    table.sort(pool, function(a, b)
        if a.xpPerMin ~= b.xpPerMin then return a.xpPerMin > b.xpPerMin end
        return a.questId < b.questId
    end)
    local out, budget = {}, Bundles.IMPROVE_STEPS
    while #pool > 0 and #out < Bundles.MAX_BUNDLES do
        local best
        local tried = 0
        for _, seed in ipairs(pool) do
            if tried >= Bundles.SEEDS then break end
            if not seed.after and (seed.xp and seed.xp.total or 0) > 0 then
                tried = tried + 1
                local b = grow(seed, pool, ctx)
                if not best or b.xpPerMin > best.xpPerMin then best = b end
            end
        end
        if not best then break end
        best = tripRule(best, ctx)
        if budget > 0 then
            local used
            best, used = improve(best, pool, ctx, budget)
            budget = budget - used
        end
        out[#out + 1] = best
        local taken = {}
        for _, m in ipairs(best.members) do taken[m] = true end
        local rest = {}
        for _, s in ipairs(pool) do if not taken[s] then rest[#rest + 1] = s end end
        -- A follow-up whose quests went to another bundle has no place left.
        local left = {}
        for _, s in ipairs(rest) do left[s.questId] = true end
        pool = {}
        for _, s in ipairs(rest) do
            local ok = true
            for _, pre in ipairs(s.after or {}) do if not left[pre] then ok = false end end
            if ok then pool[#pool + 1] = s end
        end
    end
    table.sort(out, function(a, b) return a.xpPerMin > b.xpPerMin end)
    -- Exploration margin: within 5%, the bundle that would cut uncertainty most goes first.
    -- Bundle scores are cached on ctx and reused by later passes, so label copies, never the
    -- cached tables.
    for i, b in ipairs(out) do out[i] = Bundles.Copy(b) end
    if #out >= 2 and out[2].xpPerMin >= out[1].xpPerMin * (1 - Bundles.EXPLORE)
       and out[2].xpPerMin >= (ctx.baseline or 0)
       and out[2].uncertainty > out[1].uncertainty then
        out[1], out[2] = out[2], out[1]
        out[1].explore = true
    end
    for i, b in ipairs(out) do b.id = "b:" .. i end
    return out
end

-- A shallow copy of a bundle score, for plan-specific labels (id, explore, kept).
function Bundles.Copy(b)
    local c = {}
    for k, v in pairs(b) do c[k] = v end
    return c
end
