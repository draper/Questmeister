-- Logic/Stall.lua: StallWatch and the quest gap (OPTIMIZER.md 9.3, 9.5; ARCHITECTURE.md 4.6). Pure Lua 5.1.
-- StallWatch compares live XP per active minute with the plan's own prediction, so a stall means
-- execution is slower than the plan, never that a quest or a zone is poor. The quest gap check
-- notices when the quests in reach are mostly a few levels too high and lists what closes the gap.
local _, QM = ...
local Logic = QM.Logic or {}
QM.Logic = Logic

local Stall = {
    ACTIVE_GAP = 120,       -- seconds; a longer gap between events is away time
    SPAN = 20 * 60,         -- active seconds for rule 1 (start)
    SLOW = 0.5,             -- rule 1: under half the plan's rate (start)
    DRY_SPAN = 10 * 60,     -- rule 2: no XP in this many active seconds (start)
    DEATH_SPAN = 30 * 60,   -- rule 3 needs at least this much active time (start)
    QUIET = 20 * 60,        -- active seconds before the same rule may fire again (start)
    -- quest gap (9.5)
    TOO_HIGH = 2,           -- target mobs more than this many levels above the character (start)
    GAP_SHARE = 0.75,       -- share of quests in reach that must be too high (start)
    REACH_MIN = 15,         -- minutes: pickups in this zone this close count as in reach (start)
    GAP_LEVELS = 6,         -- levels looked ahead for L*
}
Logic.Stall = Stall

-- ------------------------------------------------------------------ StallWatch

function Stall.New(rules)
    return { active = 0, lastT = nil, samples = {}, deaths = {}, lastXpAt = 0, fired = {}, lastRule = nil,
             lastFireAt = nil, planRate = nil, planAt = 0, dry = false, rules = rules }
end

-- Time moves on: t is a game timestamp in seconds. Gaps over ACTIVE_GAP are dropped.
function Stall.Tick(w, t)
    if type(t) ~= "number" then return end
    if w.lastT and t > w.lastT then
        local gap = t - w.lastT
        if gap <= Stall.ACTIVE_GAP then w.active = w.active + gap end
    end
    w.lastT = t
end

function Stall.Xp(w, amount)
    if type(amount) ~= "number" or amount <= 0 then return end
    w.samples[#w.samples + 1] = { at = w.active, xp = amount }
    w.lastXpAt = w.active
    while #w.samples > 0 and w.samples[1].at < w.active - Stall.SPAN do table.remove(w.samples, 1) end
end

-- Deaths older than an hour of active time are dropped.
function Stall.Death(w)
    w.deaths[#w.deaths + 1] = w.active
    while #w.deaths > 0 and w.deaths[1] < w.active - 3600 do table.remove(w.deaths, 1) end
end

-- A new plan resets what the rate is compared against.
function Stall.Plan(w, xpPerMin)
    w.planRate = xpPerMin
    w.planAt = w.active
end

function Stall.SetDry(w, on) w.dry = on and true or false end

-- XP per active minute over the last SPAN active seconds.
function Stall.Rate(w)
    local from = w.active - Stall.SPAN
    local xp = 0
    for _, s in ipairs(w.samples) do if s.at >= from then xp = xp + s.xp end end
    local span = math.min(Stall.SPAN, w.active)
    return span > 0 and xp / (span / 60) or 0
end

-- Checks the four rules; returns nil or { rule, text, expected, actual }. A rule that fired stays
-- quiet for QUIET active seconds of its own.
function Stall.Check(w)
    local found
    local maxDeaths = (w.rules and w.rules.maxDeathsPerHour) or 1
    if w.planRate and w.planRate > 0 and w.active - w.planAt >= Stall.SPAN then
        local rate = Stall.Rate(w)
        if rate < Stall.SLOW * w.planRate then
            found = { rule = "slow", expected = w.planRate, actual = rate,
                      text = string.format("XP is under half the plan's pace for 20 active minutes (plan %d XP/min, now %d).",
                                           math.floor(w.planRate + 0.5), math.floor(rate + 0.5)) }
        end
    end
    if not found and w.active - w.lastXpAt >= Stall.DRY_SPAN and w.active >= Stall.DRY_SPAN then
        found = { rule = "noXp", text = "No XP in 10 active minutes." }
    end
    if not found and w.active >= Stall.DEATH_SPAN then
        local n = 0
        for _, at in ipairs(w.deaths) do if at >= w.active - 3600 then n = n + 1 end end
        local hours = math.min(3600, w.active) / 3600
        if n / hours > maxDeaths and n >= 2 then
            found = { rule = "deaths", actual = n / hours,
                      text = string.format("%d deaths in the last %d active minutes, over the limit of %d an hour.",
                                           n, math.floor(hours * 60 + 0.5), maxDeaths) }
        end
    end
    if not found and w.dry then
        found = { rule = "dry", text = "This zone has less quest XP left than an hour of farming here." }
    end
    if not found then return nil end
    -- Each rule has its own quiet time: another rule firing does not silence this one.
    local last = w.fired[found.rule]
    if last and w.active - last < Stall.QUIET then
        return nil
    end
    w.fired[found.rule] = w.active
    w.lastRule, w.lastFireAt = found.rule, w.active
    return found
end

-- ------------------------------------------------------------------ quest gap (9.5)

-- Average target mob level over a quest's kill work, or nil when it has none.
local function targetLevel(score)
    local sum, n = 0, 0
    for _, item in ipairs(score.items or {}) do
        if (item.kills or 0) > 0 and item.mobLevel then sum, n = sum + item.mobLevel, n + 1 end
    end
    return n > 0 and sum / n or nil
end

-- Is a quest too high at level L? Target mobs over TOO_HIGH above, an elite not soloed, or the
-- death-rate rule. reason names which.
function Stall.TooHigh(f, score, level, rules)
    local R = Logic.Rules
    local elite = R.EliteLevel(f)
    if elite and not rules.groupElites and elite > (rules.soloEliteMax or 0) then return true, "elite" end
    local M = score and targetLevel(score) or nil
    if not M and f.level then M = f.level end
    if M and M - level > Stall.TOO_HIGH then return true, "level" end
    if score and R.Danger(score.risk.deathsPerHour, rules) then return true, "danger" end
    return false
end

-- Detects the gap and scores the options. input = { facts = list, ctx (Estimate ctx), rules,
-- scored = eligible QuestScores, bundles, baseline = { rate, spot }, farm = list of farm spots,
-- estimateAt = function(level) -> scores, bundles, baseline }. Returns ZoneAdvice or nil.
function Stall.Gap(input)
    local ctx, rules = input.ctx, input.rules
    local L = ctx.level
    local reach, high = {}, 0
    for _, f in ipairs(input.facts or {}) do
        local id = f.questId
        local inLog = ctx.inLog and ctx.inLog[id]
        local zoneOk = inLog or (f.giver and f.giver.uiMapId == ctx.uiMapId)
        local legOk = inLog or ((ctx.legMinutes and ctx.legMinutes[id]) or 0) <= Stall.REACH_MIN
        local okRules, why = Logic.Rules.Check(f, { level = L + Stall.GAP_LEVELS, completed = ctx.completed,
                                                     inLog = ctx.inLog, hidden = ctx.hidden },
                                               { dungeons = false, groupElites = true, soloEliteMax = 99,
                                                 grayCutoff = rules.grayCutoff, maxDeathsPerHour = 99 })
        local gray = f.level and L - f.level > rules.grayCutoff
        if zoneOk and legOk and okRules and not gray and not Logic.Rules.IsDungeon(f)
           and not (ctx.complete and ctx.complete[id]) then
            local score = input.byId and input.byId[id]
            local tooHigh = Stall.TooHigh(f, score, L, rules)
            if not tooHigh and (f.requiredLevel or 1) > L then tooHigh = true end
            reach[#reach + 1] = { facts = f, high = tooHigh }
            if tooHigh then high = high + 1 end
        end
    end
    if #reach == 0 or high / #reach < Stall.GAP_SHARE then return nil end
    local base = input.baseline and input.baseline.rate or 0
    local ids = {}
    for _, r in ipairs(reach) do ids[#ids + 1] = r.facts.questId end
    local top = input.localBest and input.localBest(ids)
    if top and top.xpPerMin >= base then return nil end

    -- L*: the lowest level where a blocked quest stops being too high and beats the baseline there.
    local target
    for l = L + 1, L + Stall.GAP_LEVELS do
        local scores, baseAt = input.estimateAt(l)
        for _, r in ipairs(reach) do
            if r.high then
                local s = scores[r.facts.questId]
                if s and not Stall.TooHigh(r.facts, s, l, rules) and s.xpPerMin >= (baseAt or 0) then
                    target = l
                    break
                end
            end
        end
        if target then break end
    end
    target = target or (L + 1)
    local xpNeeded = Logic.Estimate.XpTo(L, ctx.xp, ctx.xpMax, target)

    local options = {}
    -- (a) mob farming at the best nearby spot, travel there included.
    if rules.mobFarming and input.farm and input.farm.rate and input.farm.rate > 0 then
        local f = input.farm
        local minutes = (f.legMin or 0) + xpNeeded / f.rate
        options[#options + 1] = {
            action = "farm", xpPerHour = xpNeeded / minutes * 60, minutes = minutes, targetLevel = target,
            xpNeeded = xpNeeded, spotRate = input.farmRate or f.rate,
            reason = string.format("Farm %s%s, about %s XP to level %d", f.name or "level-appropriate mobs",
                                   f.where and (" near " .. f.where) or "", Stall.Commas(xpNeeded), target),
        }
    end
    -- (b) lower-level quests (green or yellow) in a reachable zone, travel there and back included.
    local q = input.lowBundle
    if type(q) == "function" then q = q() end
    if q and q.xp > 0 then
        local trip = q.tripMin or 0
        local minutes = q.minutes + trip * 2
        options[#options + 1] = {
            action = "quests", xpPerHour = q.xp / minutes * 60, minutes = minutes, targetLevel = target,
            xpNeeded = xpNeeded, questIds = q.questIds,
            reason = string.format("%s quests at your level, %d min travel", q.where or "Nearby",
                                   math.floor(trip + 0.5)),
        }
    end
    table.sort(options, function(a, b) return a.xpPerHour > b.xpPerHour end)
    local best = options[1]
    return {
        action = best and best.action or "farm", reason = "questGap", fromMap = ctx.uiMapId,
        targetLevel = target, xpNeeded = xpNeeded, options = options, inReach = #reach, tooHigh = high,
        stayXpPerMin = top and top.xpPerMin or 0, baselineXpPerMin = base,
        text = best and string.format("Quests here are too high for now (%d of %d). %s (%s XP/hr).", high, #reach,
                                      best.reason, Stall.Commas(best.spotRate and best.spotRate * 60 or best.xpPerHour))
               or string.format("Quests here are too high for now (%d of %d).", high, #reach),
    }
end

function Stall.Commas(n)
    local v = math.floor((n or 0) + 0.5)
    local s = tostring(math.abs(v))
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    out = (out:gsub("^,", ""))
    if v < 0 then out = "-" .. out end
    return out
end
