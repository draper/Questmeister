-- Scoring pass: Zone Feed keeps the guide favor row of a quest whose band does not hold the
-- player's level, so the level fade applies; currency, repeatable and empty no-XP quests get no
-- invented XP; red quests (6 or more levels above the player) keep a small share of their XP.
-- Usage: lua5.1 tools/test_scoring_pass.lua <repo>

local REPO = arg[1] or "."
local passed, failed = 0, 0
local function ok(cond, name)
    if cond then passed = passed + 1 io.write("PASS ", name, "\n")
    else failed = failed + 1 io.write("FAIL ", name, "\n") end
end

-- ---------------------------------------------------------------- optimizer side
local load = dofile(REPO .. "/tools/layers_load.lua")
local QM = load(REPO)
local Own, E, Rules, Opt = QM.Data.Own, QM.Logic.Estimate, QM.Logic.Rules, QM.Logic.Optimizer
local F = QM.Data.GuideFavor
F.Load(QM.Data.GuideFavorData, "public")

local function ctxFor(f, level, inLog)
    local favor = {}
    for _, r in ipairs(F.Select(Own.QuestsInZone(f.giver.uiMapId))) do favor[r.questId] = r end
    return { level = level, xp = 0, xpMax = E.LEVEL_XP[level], rested = 0, position = f.giver, uiMapId = f.giver.uiMapId,
        cells = {}, favor = favor, favorActive = true, inLog = inLog or {}, complete = {}, completed = {}, facts = {},
        rules = Rules.defaults, legMinutes = {} }
end

ok(E.CurrencyQuest(Own.Facts(9259)), "9259 Traitor to the Bloodsail is a no-XP currency quest")
for _, id in ipairs({ 8193, 7838, 3645 }) do
    local f = Own.Facts(id)
    ok(E.CurrencyQuest(f) or E.EmptyShell(f), id .. " " .. tostring(f.name) .. " is a no-XP currency or empty quest")
end
ok(not E.CurrencyQuest(Own.Facts(185)) and not E.EmptyShell(Own.Facts(185)), "185 Tiger Mastery is an ordinary quest")

local zones = { { 1434, "STV" }, { 1431, "Duskwood" }, { 1437, "Wetlands" } }
local function eligible(f, zone)
    if not f or f.faction == "H" or not f.giver or f.giver.uiMapId ~= zone then return false end
    if not Rules.Check(f, { level = 30, completed = {}, inLog = {}, hidden = {} }, Rules.defaults) then return false end
    return (f.level or 0) >= 25
end
local function rankEstimate(zone)
    local list = {}
    for _, id in ipairs(Own.QuestsInZone(zone)) do
        local f = Own.Facts(id)
        if eligible(f, zone) then
            local s = E.Quest(f, ctxFor(f, 30))
            list[#list + 1] = { id = id, xpm = s.xpPerMin, s = s, f = f }
        end
    end
    table.sort(list, function(a, b) return a.xpm > b.xpm end)
    return list
end

for _, z in ipairs(zones) do
    local list = rankEstimate(z[1])
    local rank = {}
    for i, q in ipairs(list) do rank[q.id] = i end
    for i = 1, math.min(5, #list) do
        io.write(string.format("NOTE %s Estimate #%d %d %s lv%s %.1f XP/min\n", z[2], i, list[i].id, list[i].f.name,
            tostring(list[i].f.level), list[i].xpm))
    end
    for _, id in ipairs({ 9259, 8193, 7838, 3645 }) do
        if rank[id] then
            local q = list[rank[id]]
            ok(q.s.xp.base == 0 and (rank[id] > 5), id .. " gets 0 XP and is not in the " .. z[2] .. " top 5 (rank " .. rank[id] .. ")")
        end
    end
    if z[1] == 1434 then
        ok(rank[9259] ~= nil and rank[9259] > 5, "9259 is not in the STV top 5 at level 30 (rank " .. tostring(rank[9259]) .. ")")
        local bestGuide
        for i, q in ipairs(list) do
            local row = F.Select({ q.id })[1]
            if not bestGuide and row and (row.favor == "one" or row.favor == "both") and (q.f.level or 0) >= 31 and (q.f.level or 0) <= 35 then
                bestGuide = i
            end
        end
        ok(rank[606] ~= nil and bestGuide ~= nil and rank[606] > bestGuide,
            "606 Scaring Shaky (lv41) ranks below the best level 31-35 STV guide quest (ranks " .. tostring(rank[606]) .. " vs " .. tostring(bestGuide) .. ")")
        local f606 = Own.Facts(606)
        local s = E.Quest(f606, ctxFor(f606, 30))
        ok(s.xp.quest < 3300 * 0.2, "606 keeps a small share of its XP at level 30 (" .. tostring(s.xp.quest) .. ")")
        local sLog = E.Quest(f606, ctxFor(f606, 30, { [606] = true }))
        ok(sLog.xp.quest == 3300, "606 already in the log keeps its XP (" .. tostring(sLog.xp.quest) .. ")")
    end
end

-- Orange quests 3 to 5 levels above the player are not treated as red.
local orange = { questId = 1, level = 35 }
ok(not E.RedQuest(orange, 30, false) and not E.RedQuest({ level = 33 }, 30, false), "level 33 and 35 quests at level 30 are not red")
ok(E.RedQuest({ level = 36 }, 30, false), "a level 36 quest at level 30 is red")

-- Opt.Compute over the STV candidates.
do
    local facts, cands = {}, {}
    for _, id in ipairs(Own.QuestsInZone(1434)) do
        local f = Own.Facts(id)
        if eligible(f, 1434) then facts[#facts + 1] = f cands[#cands + 1] = { questId = id, minutes = 1 } end
    end
    local favor = {}
    for _, r in ipairs(F.Select(Own.QuestsInZone(1434))) do favor[#favor + 1] = r end
    local g = Own.Facts(575).giver
    local plan = Opt.Compute({ player = { key = "char:1", level = 30, xp = 0, xpMax = E.LEVEL_XP[30], rested = 0,
        position = { uiMapId = 1434, x = g.x, y = g.y }, questLog = {}, completed = {}, abandoned = {} },
        facts = facts, candidates = cands, cells = {}, favor = favor, favorSource = "public-rows", uiMapId = 1434, now = 0 })
    local planned = {}
    for _, b in ipairs(plan.bundles or {}) do
        for _, st in ipairs(b.stops or {}) do for _, q in ipairs(st.questIds or {}) do planned[q] = true end end
    end
    for _, s in ipairs(plan.steps or {}) do if s.questId then planned[s.questId] = true end end
    for i, b in ipairs(plan.bundles or {}) do
        if i <= 3 then io.write("NOTE Opt.Compute STV bundle #", i, " ", table.concat(b.questIds or {}, ","), string.format(" %.1f XP/min", b.xpPerMin or 0), "\n") end
    end
    local top = plan.bundles and plan.bundles[1]
    local bad = false
    for _, q in ipairs(top and top.questIds or {}) do if q == 9259 or q == 606 or q == 8193 or q == 7838 or q == 3645 then bad = true end end
    ok(top ~= nil and not bad, "Opt.Compute top STV bundle at level 30 has none of 9259, 606, 8193, 7838, 3645")
end

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
