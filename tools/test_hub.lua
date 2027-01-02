-- Hub pickup-first: at a hub with several quests to pick up, every pickup there comes before any
-- objective or travel away; turn-ins due at the hub come first, then the pickups.
-- Usage: lua5.1 tools/test_hub.lua <repo>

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
local E, Opt = L.Estimate, L.Optimizer

local w = W.World(5)
local z = W.Zone(w, 1, "Shimmering Flats", 0, 0, 28, 32)
local hub = {}
for i = 1, 5 do hub[i] = W.Npc(w, z, 0.50 + i * 0.004, 0.50) end
local qs = {}
for i = 1, 5 do
    qs[i] = W.Quest(w, { name = "Raceway " .. i, level = 30, xp = 0, giver = hub[i],
        objectives = { { type = "monster", count = 8 + i, level = 30, site = W.Spot(z, 0.2 + i * 0.1, 0.85), spawns = 20 } } })
end
local gray = W.Quest(w, { name = "Old Hub Errand", level = 15, xp = 500, giver = hub[1], objectives = {} })
local here = W.Spot(z, 0.51, 0.50)

local function plan(log, facts)
    facts = facts or qs
    local all = {}
    for _, f in ipairs(facts) do all[#all + 1] = f end
    all[#all + 1] = gray
    local cands = {}
    for _, f in ipairs(all) do cands[#cands + 1] = { questId = f.questId, minutes = 1 } end
    return Opt.Compute({ player = { key = "char:3", level = 30, xp = 0, xpMax = E.LEVEL_XP[30], rested = 0,
        position = here, questLog = log, completed = {}, abandoned = {} },
        facts = (function() local t = {} for _, f in ipairs(all) do t[#t + 1] = f end return t end)(),
        candidates = cands, cells = {}, favor = {}, uiMapId = 1, now = 0 })
end

local function show(p, label)
    io.write("-- ", label, " scored=", tostring(p.scoredCount), " picks=", #p.picks, " bundles=", #p.bundles, "\n")
    for bi, b in ipairs(p.bundles) do
        local t = {}
        for _, st in ipairs(b.stops) do t[#t + 1] = st.type .. "[" .. table.concat(st.questIds, ",") .. "]" end
        io.write("   bundle ", bi, " ", string.format("%.1f", b.xpPerMin * 60), " ", table.concat(t, " > "), "\n")
    end
    for _, st in ipairs(p.steps) do io.write("   step ", st.n, " ", st.questId, " ", st.stop, "\n") end
end

-- Derived rewards are used only for the pickup-ordering checks below. They put every quest at
-- 1.25 times the no-data farming rate so that all five pickups are planned; they are higher than
-- typical level 30 rewards. The fixed realistic case at the end checks which quests are selected.
local firstObjective = qs[1].objectives[1]
local farmLevel = (firstObjective.mobLevelMin + firstObjective.mobLevelMax) / 2
local noDataFarm = E.FarmRate(farmLevel, false, { level = 30, cells = {}, rested = 0 }, firstObjective)
local initial = plan({})
for _, q in ipairs(qs) do
    local sc = initial.scores[q.questId]
    local otherXp = sc.xp.total - sc.xp.quest
    q.xp = math.max(1, math.ceil(1.25 * noDataFarm * sc.minutes.total - otherXp))
end

-- One of the five already picked up.
local p = plan({ { id = qs[1].questId, complete = false, progress = {} } })
show(p, "one picked up")
local first4 = true
for i = 1, 4 do
    local st = p.steps[i]
    if not st or st.stop ~= "pickup" then first4 = false end
end
ok(first4 and p.steps[5] and p.steps[5].stop ~= "pickup", "with one already picked up, the other four hub pickups come first")
local lines = L.Explain.Lines(p, true, 3)
local said = false
for _, l in ipairs(lines) do if l:match("^Next: pick up .* %(1 of 4 here%)") then said = true end end
ok(said, "the top step says pick up X (1 of 4 here): " .. tostring(lines[1]) .. " | " .. tostring(lines[2]))

local p0 = plan({})
show(p0, "none picked up")
local first5 = true
for i = 1, 5 do
    local st = p0.steps[i]
    if not st or st.stop ~= "pickup" then first5 = false end
end
ok(first5, "standing at the hub with five to pick up, the first 5 steps are pickups")

-- Turn-ins due at the hub come before the pickups there.
local done1 = W.Quest(w, { name = "Raceway Done", level = 30, xp = 2000, giver = W.Npc(w, z, 0.8, 0.2),
    turnIn = hub[2], objectives = { { type = "monster", count = 5, level = 30, site = W.Spot(z, 0.8, 0.3), spawns = 20 } } })
local pt = plan({ { id = done1.questId, complete = true, progress = {} } }, { done1, qs[1], qs[2], qs[3], qs[4], qs[5] })
show(pt, "turn-in due")
ok(pt.steps[1] and pt.steps[1].stop == "turnin" and pt.steps[1].questId == done1.questId, "the turn-in due at the hub is first")
local next5 = true
for i = 2, 6 do
    local st = pt.steps[i]
    if not st or st.stop ~= "pickup" then next5 = false end
end
ok(next5, "then the five hub pickups")
local grayStep = false
for _, st in ipairs(p.steps) do if st.questId == gray.questId then grayStep = true end end
ok(not grayStep, "a gray quest at the hub is not a pickup step")


-- (1) No pick beats farming: nothing at the hub is promoted and no Next line.
local wp = plan({})
wp.picks = {}
wp.steps = L.Explain.Steps(wp)
local scoredAll = {}
for _, b in ipairs(wp.bundles) do for _, m in ipairs(b.members) do scoredAll[#scoredAll + 1] = m end end
Opt.HubFirst(wp, scoredAll, { position = here })
local promoted = false
for _, st in ipairs(wp.steps) do if st.hub then promoted = true end end
ok(not promoted, "with no pick, no hub step is promoted")
local noNext = true
for _, l in ipairs(L.Explain.Lines(wp, true, 3)) do if l:match("^Next: ") then noNext = false end end
ok(noNext, "with no pick, no Next line is printed")

-- (2) A follow-up whose head is not turned in yet is not a hub pickup, even as a pick member.
local pf = plan({})
local base = pf.steps
local pickMember = pf.picks[1].members[1]
local followMember = { questId = 999001, inLog = false, after = { pickMember.questId },
                       facts = { name = "Raceway Follow", giver = hub[2] } }
pf.picks[1].members[#pf.picks[1].members + 1] = followMember
local scoredF = {}
for _, b in ipairs(pf.picks) do for _, m in ipairs(b.members) do scoredF[#scoredF + 1] = m end end
pf.steps = base
Opt.HubFirst(pf, scoredF, { position = here })
local fuPromoted, pickPromoted = false, false
for _, st in ipairs(pf.steps) do
    if st.questId == followMember.questId and st.hub then fuPromoted = true end
    if st.questId == pickMember.questId and st.hub then pickPromoted = true end
end
ok(pickPromoted, "a pickable hub quest in the picks is promoted")
ok(not fuPromoted, "a follow-up whose head is not turned in is not promoted as a hub pickup")

-- Fixed realistic rewards: 2500 XP each, close to the median level 30 quest reward (2450 XP).
local function selected(pl)
    local got = {}
    for _, b in ipairs(pl.picks or {}) do
        for _, m in ipairs(b.members or {}) do got[m.questId] = true end
    end
    local names = {}
    for i, q in ipairs(qs) do
        if got[q.questId] then names[#names + 1] = tostring(i) end
    end
    return table.concat(names, ",")
end

local function pickupIds(pl)
    local names = {}
    local indices = {}
    for i, q in ipairs(qs) do indices[q.questId] = tostring(i) end
    for _, st in ipairs(pl.steps or {}) do
        if st.stop == "pickup" and indices[st.questId] then names[#names + 1] = indices[st.questId] end
    end
    return table.concat(names, ",")
end

for _, q in ipairs(qs) do q.xp = 2500 end
local fixed = plan({})
show(fixed, "fixed 2500 XP")
ok(math.abs(fixed.baselineXpPerMin - 254.22) < 0.01 and math.abs(fixed.baselineXpPerMin - noDataFarm) < 0.01,
    string.format("fixed 2500 XP: the no-data farm baseline is about 254 XP/min (%.2f)", fixed.baselineXpPerMin))
ok(selected(fixed) == "1,2,3,4" and pickupIds(fixed) == "1,2,3,4",
    "fixed 2500 XP: Raceway 1, 2, 3 and 4 are kept and picked up first; Raceway 5 is dropped (selected "
    .. selected(fixed) .. ")")

local fixedOne = plan({ { id = qs[1].questId, complete = false, progress = {} } })
ok(selected(fixedOne) == "1,2,3,4" and pickupIds(fixedOne) == "2,3,4",
    "fixed 2500 XP with Raceway 1 already picked up: Raceway 2, 3 and 4 are picked up; Raceway 5 is dropped")

-- Each quest on its own beats farming only above the reward that matches the no-data FarmRate.
for i, q in ipairs(qs) do
    local sc = fixed.scores[q.questId]
    local otherXp = sc.xp.total - sc.xp.quest
    local threshold = noDataFarm * sc.minutes.total - otherXp
    q.xp = 2500
    local soloFixed = plan({}, { q })
    ok(2500 < threshold and soloFixed.scores[q.questId].xpPerMin < noDataFarm and #soloFixed.picks == 0,
        string.format("fixed 2500 XP: Raceway %d alone is below farming; it needs more than %.0f XP", i, threshold))
    q.xp = math.floor(threshold) - 1
    local below = plan({}, { q })
    q.xp = math.ceil(threshold) + 1
    local above = plan({}, { q })
    ok(below.scores[q.questId].xpPerMin < noDataFarm and #below.picks == 0
       and above.scores[q.questId].xpPerMin > noDataFarm and #above.picks == 1,
        string.format("Raceway %d alone switches from farming to questing at the FarmRate break-even", i))
    q.xp = 2500
end

-- Bundles slower than farming are filtered out of the picks.
local function filteredCorrectly(pl)
    local picked = {}
    for _, b in ipairs(pl.picks or {}) do picked[b] = true end
    local below, above = 0, 0
    for _, b in ipairs(pl.bundles or {}) do
        if b.xpPerMin < pl.baselineXpPerMin then
            below = below + 1
            if picked[b] then return false, below, above end
        else
            above = above + 1
            if not picked[b] then return false, below, above end
        end
    end
    return true, below, above
end

do
    local good, below, above = filteredCorrectly(fixed)
    ok(good and below > 0 and above > 0,
        string.format("bundles below the farm baseline are filtered out while faster bundles are kept (%d below, %d above)", below, above))
    ok(filteredCorrectly(fixedOne), "bundles below the farm baseline are also filtered out when a quest is already picked up")

    for _, q in ipairs(qs) do q.xp = 500 end
    local low = plan({})
    local lowGood, lowBelow = filteredCorrectly(low)
    ok(lowGood and lowBelow > 0 and #low.picks == 0 and pickupIds(low) == "",
        "when every bundle is below the farm baseline, no hub quest is picked up")
end

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
