-- Logic/Explain.lua: every plan's DecisionRecord and the chat text for /qm plan (ARCHITECTURE.md 4.4).
-- Pure Lua 5.1. Every term is a number, so a wrong pick can be traced to the term that was off.
local _, QM = ...
local Logic = QM.Logic or {}
QM.Logic = Logic

local Explain = { ENGINE = "0.2.7.47", WEIGHTS = "start-1", KEEP = 50 }
Logic.Explain = Explain

local function commas(n) return Logic.Stall.Commas(n) end
local function round(n) return math.floor((n or 0) + 0.5) end

-- The short reason for one bundle.
function Explain.Reason(b, baseline)
    local parts = {}
    local n = #b.questIds
    local stops = #b.stops
    if n > 1 then parts[#parts + 1] = string.format("%d quests, %d stops", n, stops) end
    if (b.breakdown.chainXp or 0) > 0.1 * b.xp then parts[#parts + 1] = "opens follow-ups" end
    if (b.breakdown.guideFactor or 1) > 1.02 then parts[#parts + 1] = "guide favor"
    elseif (b.breakdown.guideFactor or 1) < 0.98 then parts[#parts + 1] = "low guide favor" end
    if baseline and baseline > 0 then
        local m = b.xpPerMin / baseline - 1
        if m >= 0 then parts[#parts + 1] = string.format("beats farming by %d%%", round(m * 100))
        else parts[#parts + 1] = string.format("%d%% under farming", round(-m * 100)) end
    end
    if b.explore then parts[#parts + 1] = "close call, sharpens estimates" end
    if b.kept then parts[#parts + 1] = "kept: under 10% from the next best" end
    if b.guess then
        parts[#parts + 1] = "guess" .. (#b.why > 0 and (": " .. table.concat(b.why, ", ")) or "")
    end
    return table.concat(parts, "; ")
end

-- PlanSteps for the tracker: the bundles' stops in order, one step per quest.
function Explain.Steps(plan)
    local steps, seen = {}, {}
    for _, b in ipairs(plan.picks or plan.bundles or {}) do
        local reason = Explain.Reason(b, plan.baselineXpPerMin)
        for _, st in ipairs(b.stops) do
            for _, q in ipairs(st.questIds) do
                if not seen[q] then
                    seen[q] = true
                    steps[#steps + 1] = { n = #steps + 1, questId = q, bundleId = b.id, stop = st.type,
                                          xp = b.xp, minutes = b.minutes, xpPerHour = round(b.xpPerMin * 60),
                                          reason = reason, guess = b.guess }
                end
            end
        end
    end
    return steps
end

function Explain.Record(plan, input)
    local p = input.player or {}
    local quests = {}
    for _, b in ipairs(plan.bundles or {}) do
        for _, s in ipairs(b.members) do
            quests[#quests + 1] = { questId = s.questId, xp = s.xp, minutes = s.minutes, risk = s.risk,
                                    guide = s.guide, speeds = s.speeds, confidence = s.confidence }
        end
    end
    local runnersUp = {}
    local top = plan.bundles and plan.bundles[1]
    for i = 2, #(plan.bundles or {}) do
        local b = plan.bundles[i]
        local why = "rate"
        if top and b.breakdown.travelMin > top.breakdown.travelMin * 1.5 then why = "travel" end
        runnersUp[#runnersUp + 1] = { bundleId = b.id, xpPerMin = b.xpPerMin,
                                      lostBy = top and top.xpPerMin > 0 and 1 - b.xpPerMin / top.xpPerMin or 0, why = why }
    end
    return {
        at = input.now or p.at or 0, engine = Explain.ENGINE, weights = Explain.WEIGHTS, trigger = input.trigger or "command",
        player = { level = p.level, xp = p.xp, rested = p.rested, uiMapId = plan.uiMapId },
        plan = plan, quests = quests, runnersUp = runnersUp, baselineXpPerMin = plan.baselineXpPerMin,
        zoneAdvice = plan.zoneAdvice, filtered = plan.filtered,
    }
end

-- A full stop after a name, unless the name already ends in one.
function Explain.Stop(text)
    local last = tostring(text or ""):sub(-1)
    if last == "." or last == "!" or last == "?" then return "" end
    return "."
end

local function names(b, max)
    local list = {}
    for i, s in ipairs(b.members) do
        if i > max then
            list[#list + 1] = string.format("+%d more", #b.members - max)
            break
        end
        list[#list + 1] = s.name or ("Quest " .. s.questId)
    end
    return table.concat(list, ", ")
end

-- Chat lines for /qm plan: the top bundles with XP per hour and the reason, then any gap advice.
function Explain.Lines(plan, on, count)
    count = count or 3
    local lines = {}
    lines[#lines + 1] = string.format("Engine %s. Level %d, %d quests scored, %d left out. Farming here: %s XP/hr.",
        on and "on (it orders the tracker)" or "off (tracker keeps today's order; /qm engine on to switch)",
        plan.level or 0, plan.scoredCount or 0, #(plan.filtered or {}), commas((plan.baselineXpPerMin or 0) * 60))
    local picks = plan.picks or plan.bundles or {}
    local first = plan.steps and plan.steps[1]
    if first and first.hub then
        local verb = first.stop == "turnin" and "turn in " or "pick up "
        lines[#lines + 1] = string.format("Next: %s%s (%d of %d here).",
            verb, first.name or ("quest " .. tostring(first.questId)), first.hub.n, first.hub.m)
    end
    local base = plan.baselineXpPerMin or 0
    if #picks == 0 then
        if #(plan.bundles or {}) == 0 then
            lines[#lines + 1] = "No quest bundle to suggest here."
        elseif base > 0 then
            lines[#lines + 1] = string.format("No quest here beats farming (%s XP/hr).", commas(base * 60))
        end
    end
    for i = 1, math.min(count, #picks) do
        local b = picks[i]
        local nm = names(b, 3)
        lines[#lines + 1] = string.format("%d. %s XP/hr, %s XP in %d min: %s%s %s", i, commas(b.xpPerMin * 60),
            commas(b.xp), round(b.minutes), nm, Explain.Stop(nm), Explain.Reason(b, plan.baselineXpPerMin))
    end
    if plan.farmTop then
        if plan.rulesFarming == false then
            lines[#lines + 1] = "Top step: travel to a zone with quests at your level; no quest here beats farming and farming is off."
        else
            local bs = plan.baselineSpot
            if plan.baselineHere == false and bs then
                lines[#lines + 1] = string.format("Top step: farm %s%s (%s XP/hr, travel there counted), no bundle beats it.",
                    bs.name or "level-appropriate mobs", bs.where and (" near " .. bs.where) or "", commas(base * 60))
            else
                lines[#lines + 1] = string.format("Top step: farm here (%s XP/hr), no bundle beats it.", commas(base * 60))
            end
        end
    end
    local adv = plan.zoneAdvice
    if adv then
        lines[#lines + 1] = adv.text
        for i, o in ipairs(adv.options or {}) do
            if i > 1 then lines[#lines + 1] = string.format("  or: %s (%s XP/hr)", o.reason, commas(o.spotRate and o.spotRate * 60 or o.xpPerHour)) end
        end
    end
    return lines
end

-- Chat lines for one quest's terms (/qm plan <questId>).
function Explain.QuestLines(plan, questId)
    for _, b in ipairs(plan.bundles or {}) do
        for _, s in ipairs(b.members) do
            if s.questId == questId then
                local m, x = s.minutes, s.xp
                return {
                    string.format("%s (%d) in %s.", s.name or "Quest", questId, b.id),
                    string.format("XP: quest %s, kills %s, chain %s. Minutes: work %.1f, travel %.1f, stops %.1f, risk %.1f.",
                        commas(x.quest), commas(x.mobShare), commas(x.chain), m.objective, m.travelShare, m.turnin, m.risk),
                    string.format("Guide favor %s (x%.2f). Speeds %s, n=%d. Spread %d%%%s.", s.guide.favor, s.guide.Gfaded,
                        s.speeds.tier, s.speeds.n, round(s.confidence.spread * 100),
                        s.confidence.guess and (", guess: " .. table.concat(s.confidence.why, ", ")) or ""),
                }
            end
        end
    end
    for _, f in ipairs(plan.filtered or {}) do
        if f.questId == questId then return { string.format("Quest %d left out: %s.", questId, f.rule) } end
    end
    return { string.format("Quest %d is not in the current plan.", questId) }
end
