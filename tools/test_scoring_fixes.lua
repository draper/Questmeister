-- Scoring fixes: quests marked available = "no" are rejected by Rules.Check and Eligible.Check
-- and left out of Opt.Compute, as candidates and as depth-1 follow-ups; guide favor rows for
-- depth-1 follow-ups are requested by Opt.Gather; the shipped guide favor table has no
-- "skipped" rows.
-- Usage: lua5.1 tools/test_scoring_fixes.lua <repo>

local REPO = arg[1] or "."
local passed, failed = 0, 0
local function ok(cond, name)
    if cond then passed = passed + 1 io.write("PASS ", name, "\n")
    else failed = failed + 1 io.write("FAIL ", name, "\n") end
end

local load = dofile(REPO .. "/tools/layers_load.lua")
local QM = load(REPO)
local Own = QM.Data.Own
local Rules, Eligible, Opt, L = QM.Logic.Rules, QM.Logic.Eligible, QM.Logic.Optimizer, QM.Logic
local F = QM.Data.GuideFavor

-- ---------------------------------------------------------------- unavailable quests
for _, id in ipairs({ 1301, 81732, 81735 }) do
    local f = Own.Facts(id)
    ok(f and f.available == "no", id .. " is compiled as available = no (" .. tostring(f and f.name) .. ")")
    local level = math.max(30, (f and f.requiredLevel) or 1, (f and f.level) or 1)
    local state = { level = level, completed = {}, inLog = {}, hidden = {} }
    local okr, why = Rules.Check(f, state, Rules.defaults)
    ok(okr == false and why == "unavailable", "Rules.Check rejects " .. id .. " (" .. tostring(okr) .. ", " .. tostring(why) .. ")")
    local oke, whyE = Eligible.Check({ id = id, minLevel = f.requiredLevel, faction = f.faction, races = f.races,
        classes = f.classes, available = f.available }, { level = level, completed = {}, faction = "A" }, {})
    ok(oke == false and whyE == "unavailable", "Eligible.Check rejects " .. id .. " (" .. tostring(oke) .. ", " .. tostring(whyE) .. ")")
end
-- A quest already in the log stays eligible.
ok(Eligible.Check({ id = 1301, available = "no" }, { level = 30, completed = {} }, { inLog = true }) == true,
    "Eligible.Check keeps an unavailable quest that is already in the log")
-- An available quest is not rejected as unavailable.
do
    local f = Own.Facts(783)
    if f and f.available ~= "no" then
        local _, why = Rules.Check(f, { level = 30, completed = {}, inLog = {}, hidden = {} }, Rules.defaults)
        ok(why ~= "unavailable", "Rules.Check does not call available quest 783 unavailable (" .. tostring(why) .. ")")
    end
end

-- Opt.Compute: unavailable quests as direct candidates.
local function copy(f, over)
    local t = {}
    for k, v in pairs(f) do t[k] = v end
    for k, v in pairs(over or {}) do t[k] = v end
    return t
end
local function planHas(plan, id)
    for _, s in ipairs(plan.steps or {}) do if s.questId == id then return true end end
    for _, b in ipairs(plan.bundles or {}) do
        for _, st in ipairs(b.stops or {}) do
            for _, q in ipairs(st.questIds or {}) do if q == id then return true end end
        end
    end
    return false
end
local function ruleOf(plan, id)
    for _, x in ipairs(plan.filtered or {}) do if x.questId == id then return x.rule end end
end

local base = Own.Facts(783) or Own.Facts(7)
local here = base.giver and { uiMapId = base.giver.uiMapId, x = base.giver.x, y = base.giver.y } or { uiMapId = 1429, x = 0.5, y = 0.5 }
local function compute(facts, cands, level)
    return Opt.Compute({ player = { key = "char:1", level = level or 30, xp = 0, xpMax = 100000, rested = 0,
        position = here, questLog = {}, completed = {}, abandoned = {} },
        facts = facts, candidates = cands, cells = {}, favor = {}, uiMapId = here.uiMapId, now = 0 })
end

do
    local facts, cands = { copy(base, { available = "yes" }) }, { { questId = base.questId, minutes = 1 } }
    for _, id in ipairs({ 1301, 81732, 81735 }) do
        facts[#facts + 1] = copy(Own.Facts(id))
        cands[#cands + 1] = { questId = id, minutes = 1 }
    end
    local plan = compute(facts, cands, 30)
    for _, id in ipairs({ 1301, 81732, 81735 }) do
        ok(ruleOf(plan, id) == "unavailable", "Opt.Compute leaves out " .. id .. " as unavailable (" .. tostring(ruleOf(plan, id)) .. ")")
        ok(not planHas(plan, id), "Opt.Compute plan never includes " .. id)
    end
end

-- Opt.Compute: unavailable quest as a depth-1 follow-up of an eligible quest.
do
    local parent = copy(base, { available = "yes" })
    parent.unlocks = { 81732 }
    local lvl = math.max(parent.level or 1, 1)
    local child = copy(Own.Facts(81732), { prereqsAll = { parent.questId }, level = lvl, requiredLevel = 1, unlocks = {} })
    local plan = compute({ parent, child }, { { questId = parent.questId, minutes = 1 } }, lvl)
    ok(not planHas(plan, 81732) and plan.scoredCount == 1,
        "Opt.Compute does not score or plan unavailable follow-up 81732 of eligible quest " .. parent.questId .. " (scored " .. tostring(plan.scoredCount) .. ")")
    local control = copy(child, { available = "yes" })
    local plan2 = compute({ parent, control }, { { questId = parent.questId, minutes = 1 } }, lvl)
    ok(planHas(plan2, parent.questId), "control: the parent quest " .. parent.questId .. " is planned at level " .. lvl)
    ok(plan2.scoredCount == 2, "control: the same follow-up marked available = yes is scored as a follow-up (scored " .. tostring(plan2.scoredCount) .. ")")
    for _, x in ipairs(plan2.filtered or {}) do io.write("NOTE control filtered ", x.questId, " ", tostring(x.rule), "\n") end
    for _, s in ipairs(plan2.steps or {}) do io.write("NOTE step ", s.questId, " ", tostring(s.stop), "\n") end
    io.write("NOTE scored ", tostring(plan2.scoredCount), " bundles ", #plan2.bundles, "\n")
    for _, b in ipairs(plan2.bundles) do for _, st in ipairs(b.stops or {}) do io.write("NOTE stop ", st.type, " ", table.concat(st.questIds, ","), "\n") end end
end

-- ---------------------------------------------------------------- guide favor for follow-ups
F.Load(QM.Data.GuideFavorData, "public")
do
    local counts = { skipped = 0, none = 0 }
    local n = 0
    for _, r in ipairs(F.rows) do
        n = n + 1
        if counts[r.favor] then counts[r.favor] = counts[r.favor] + 1 end
    end
    ok(n == 6094, "shipped guide favor table has 6,094 rows (" .. n .. ")")
    ok(counts.skipped == 0, "shipped guide favor table has no skipped rows (" .. counts.skipped .. ")")
    ok(counts.none == 0, "shipped guide favor table has no none rows (" .. counts.none .. ")")
end

-- Opt.Gather asks GuidePicksRead for the candidates and the depth-1 unlocks.
do
    local unlockId
    for _, r in ipairs(F.rows) do if r.favor == "both" then unlockId = r.questId break end end
    local asked
    local saved = L.Ask
    L.Ask = function(port, request, result, payload)
        if request == "PlayerStateRead" then
            return { level = 30, questLog = {}, completed = {}, position = here }
        elseif request == "QuestCandidatesRead" then
            return { candidates = { { questId = base.questId, minutes = 1 } }, uiMapId = here.uiMapId }
        elseif request == "QuestFactsRead" then
            local out = {}
            for _, id in ipairs(payload.questIds) do
                if id == base.questId then out[#out + 1] = copy(base, { unlocks = { unlockId } })
                else out[#out + 1] = copy(Own.Facts(id) or { questId = id }) end
            end
            return { facts = out }
        elseif request == "RatesRead" then
            return { cells = {} }
        elseif request == "GuidePicksRead" then
            asked = payload.questIds
            return { rows = F.Select(payload.questIds), source = "public-rows" }
        end
        return {}
    end
    local input = Opt.Gather({})
    L.Ask = saved
    local sawBase, sawUnlock = false, false
    for _, id in ipairs(asked or {}) do
        if id == base.questId then sawBase = true end
        if id == unlockId then sawUnlock = true end
    end
    ok(sawBase and sawUnlock, "Opt.Gather asks guide favor for the candidate " .. base.questId .. " and its follow-up " .. tostring(unlockId))
    local row
    for _, r in ipairs(input and input.favor or {}) do if r.questId == unlockId then row = r end end
    ok(row ~= nil and row.favor == "both", "the follow-up " .. tostring(unlockId) .. " keeps its guide favor row (" .. tostring(row and row.favor) .. ")")
end


-- ---------------------------------------------------------------- PvP, non-Wetlands elites, and level 30 guide favor
do
    for _, id in ipairs({ 8167, 8260, 7863 }) do
        local f = Own.Facts(id)
        ok(f and f.tag == "pvp", id .. " is compiled as tag = pvp (" .. tostring(f and f.name) .. ")")
        local okr, why = Rules.Check(f, { level = 35, completed = {}, inLog = {}, hidden = {} }, Rules.defaults)
        ok(okr == false and why == "pvp", "Rules.Check rejects PvP quest " .. id .. " (" .. tostring(why) .. ")")
    end
    local f1090 = Own.Facts(1090)
    ok(f1090 and f1090.tag == "elite", "1090 (Gerenzo's Orders) is compiled as tag = elite")
    local okr1090, why1090 = Rules.Check(f1090, { level = 25, completed = {}, inLog = {}, hidden = {} }, Rules.defaults)
    ok(okr1090 == false and why1090 == "elite", "Rules.Check rejects non-Wetlands elite 1090 (" .. tostring(why1090) .. ")")
    local lv30Fav = 0
    for _, row in ipairs(QM.Data.GuideFavorData.rows or {}) do
        if row.levelBand == "26-30" and (row.favor == "one" or row.favor == "both") then
            lv30Fav = lv30Fav + 1
        end
    end
    ok(lv30Fav >= 100, "level band 26-30 has real guide favor coverage (" .. lv30Fav .. " favored rows)")
end

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
