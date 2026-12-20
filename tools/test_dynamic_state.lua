-- Dynamic state: every plan is rebuilt from the current state only. Skipped, abandoned and
-- out-of-order quests are ordinary states; the same state reached in a different order gives the
-- same plan. Through the bus: /qm plan and /qm engine, replans on turn-in and level, zone entry
-- only in the level band, and plans in slices on the scheduler.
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

local w = W.World(7)
local z = W.Zone(w, 1, "Testvale", 0, 0, 18, 22)
W.Fill(w, z, { count = 6, hubs = 2, lo = 19, hi = 21 })
local npc = W.Npc(w, z, 0.5, 0.5)
local head1 = W.Quest(w, { level = 20, xp = W.QuestXp(20), giver = npc, objectives = { { type = "monster", count = 6, level = 20, site = W.Spot(z, 0.55, 0.55), spawns = 20 } } })
local next1 = W.Quest(w, { level = 21, xp = W.QuestXp(21), giver = npc, prereqsAll = { head1.questId }, objectives = { { type = "object", count = 4, site = W.Spot(z, 0.6, 0.5) } } })
head1.unlocks = { next1.questId }
local here = W.Spot(z, 0.5, 0.5)
local state = { level = 20, log = {}, completed = {}, abandoned = {} }
local function player()
    local log = {}
    for _, q in ipairs(state.log) do log[#log + 1] = { id = q.id, complete = q.complete, progress = q.progress } end
    return { key = "char:1", level = state.level, xp = 0, xpMax = E.LEVEL_XP[state.level], rested = 0, position = here,
             questLog = log, completed = state.completed, abandoned = state.abandoned, talents = "0/31/20", class = "SHAMAN", at = 0 }
end
local function input()
    local cands = {}
    for _, f in ipairs(w.quests) do cands[#cands + 1] = { questId = f.questId, minutes = E.Leg(here, f.giver, { travelFactor = function() return 1 end }) } end
    return { player = player(), facts = w.quests, candidates = cands, cells = W.Cells("char:1", 1, state.level, 1.0, 10), favor = {}, uiMapId = 1, now = 0 }
end
local function ids(plan) return table.concat(plan.order, ",") end
local function has(plan, id) for _, q in ipairs(plan.order) do if q == id then return true end end return false end

-- Skipped prerequisite: the head is an ordinary option; the follow-up is offered only in the
-- head's loop, after it.
local p0 = Opt.Compute(input())
local function at(plan, id) for i, q in ipairs(plan.order) do if q == id then return i end end end
ok(has(p0, head1.questId) and (not has(p0, next1.questId) or at(p0, head1.questId) < at(p0, next1.questId)),
   "skipped prerequisite: head offered, follow-up only after it")
local function loopOf(plan, id)
    for _, b in ipairs(plan.bundles) do for _, q in ipairs(b.questIds) do if q == id then return b end end end
end
local fb = loopOf(p0, next1.questId)
ok(not fb or loopOf(p0, head1.questId) == fb, "a follow-up never sits in a loop without its head")
state.completed = { [head1.questId] = true }
local p1 = Opt.Compute(input())
ok(has(p1, next1.questId) and not has(p1, head1.questId), "once done, the follow-up is offered and the head is gone")
-- Out of order: a quest turned in that the old plan put last changes nothing but itself.
local lastId = p0.order[#p0.order]
state.completed = { [lastId] = true }
local p2 = Opt.Compute(input())
ok(not has(p2, lastId) and #p2.bundles > 0, "a quest done out of order just drops out")
-- Abandon: the quest is offered again as a pickup.
state.completed = {}
state.log = { { id = head1.questId } }
local withLog = Opt.Compute(input())
state.log, state.abandoned = {}, { head1.questId }
local abandoned = Opt.Compute(input())
ok(has(abandoned, head1.questId), "an abandoned quest is offered again")
-- Same state, two histories: accept A then B then abandon A, or accept B only.
local A, Bq = w.quests[1].questId, w.quests[2].questId
state.log, state.abandoned = { { id = Bq } }, { A }
local h1 = ids(Opt.Compute(input()))
state.log, state.abandoned = { { id = Bq } }, {}
local h2 = ids(Opt.Compute(input()))
ok(h1 == h2, "the same state reached two ways gives the same plan")
ok(withLog.bundles[1] and withLog.bundles[1].stops[1], "there is always a clear next action")

-- Through the bus.
local Bus = QM.Bus
local served = 0
local data = Bus.Port("Data")
data.Subscribe("PlayerStateRead", function(q) served = served + 1 local p = player() p.requestId = q.requestId data.Publish("PlayerStateLoaded", p) end)
data.Subscribe("QuestCandidatesRead", function(q) local i = input() data.Publish("QuestCandidatesLoaded", { candidates = i.candidates, uiMapId = 1, requestId = q.requestId }) end)
data.Subscribe("QuestFactsRead", function(q)
    local want, out = {}, {}
    for _, id in ipairs(q.questIds or {}) do want[id] = true end
    for _, f in ipairs(w.quests) do if want[f.questId] then out[#out + 1] = f end end
    data.Publish("QuestFactsLoaded", { facts = out, requestId = q.requestId })
end)
data.Subscribe("RatesRead", function(q) data.Publish("RatesLoaded", { cells = W.Cells("char:1", 1, state.level, 1.0, 10), requestId = q.requestId }) end)
data.Subscribe("GuidePicksRead", function(q) data.Publish("GuidePicksLoaded", { rows = {}, requestId = q.requestId }) end)
local logic = Bus.Port("Logic")
L.Settings.Reset()
L.Settings.Start(logic)
Opt.Start(logic)
local pres, notices, lists, changed = Bus.Port("Presentation"), {}, {}, {}
pres.Subscribe("NoticeRaised", function(n) notices[#notices + 1] = n end)
pres.Subscribe("QuestListPlanned", function(l) if l.source == "engine" then lists[#lists + 1] = l end end)
pres.Subscribe("SettingChanged", function(s) changed[#changed + 1] = s end)
local boot = Bus.Port("Boot")
state.log, state.abandoned, state.completed = {}, {}, {}
boot.Publish("CommandRun", { name = "engine", args = "off", requestId = "cmd:0" })
boot.Publish("CommandRun", { name = "plan", requestId = "cmd:1" })
ok(notices[#notices] and notices[#notices].lines[1]:match("^Engine off") and lists[#lists].off == true, "/qm plan prints the plan; engine off orders nothing")
boot.Publish("CommandRun", { name = "engine", args = "on", requestId = "cmd:2" })
ok(changed[#changed] and changed[#changed].value == true and L.Settings.Get("optimizerEngine") == true, "/qm engine on switches the setting")
ok(#lists > 0 and not lists[#lists].off and #lists[#lists].questIds > 0, "engine on hands the tracker its order")
local runs = Opt.runs
data.Publish("TelemetryRecorded", { type = "turnin", t = 10 })
ok(Opt.runs == runs + 1, "a turn-in replans")
data.Publish("ZoneEntered", { type = "zone", t = 20, zoneMin = 40, zoneMax = 45, level = 20 })
ok(Opt.runs == runs + 1 and Opt.skippedZones == 1, "zone entry out of the level band skips the rescore")
data.Publish("ZoneEntered", { type = "zone", t = 30, zoneMin = 18, zoneMax = 24, level = 20 })
ok(Opt.runs == runs + 2, "zone entry in the level band rescores")
-- Sliced planning on the scheduler: the plan is built over several frames and lands once.
local queue = {}
Bus.SetScheduler({ after = function(_, fn) queue[#queue + 1] = fn end, ticker = function() end })
local before = #lists
data.Publish("TelemetryRecorded", { type = "level", t = 40 })
local frames = 0
while #queue > 0 and frames < 1000 do
    local fn = table.remove(queue, 1)
    fn()
    frames = frames + 1
end
ok(#lists == before + 1 and frames > 3, "a replan runs in slices over " .. frames .. " frames and lands once")
ok(Opt.lastError == nil, "no error while slicing")
-- With the frame worker Boot gives the bus: many slices per frame, /qm plan answers when done.
local frameQueue, steps = {}, 0
Bus.SetScheduler({ after = function(_, fn) frameQueue[#frameQueue + 1] = fn end, ticker = function() end,
                   work = function(step) frameQueue[#frameQueue + 1] = function() while step() do steps = steps + 1 end end end })
local n0 = #notices
boot.Publish("CommandRun", { name = "plan", requestId = "cmd:4" })
ok(#notices == n0, "/qm plan waits for its slices")
while #frameQueue > 0 do table.remove(frameQueue, 1)() end
ok(#notices == n0 + 1 and notices[#notices].lines[1]:match("^Engine on") and steps > 3, "/qm plan prints once the sliced plan lands")
Bus.SetScheduler(nil)
boot.Publish("CommandRun", { name = "engine", args = "off", requestId = "cmd:3" })
ok(L.Settings.Get("optimizerEngine") == false and lists[#lists].off == true, "/qm engine off hands the order back")

-- Engine off: no stall bookkeeping.
local w0 = Opt.watch
local active0, samples0, deaths0 = w0.active, #w0.samples, #w0.deaths
data.Publish("TelemetryRecorded", { type = "pos", t = 5000 })
data.Publish("XpGained", { amount = 300 })
data.Publish("PlayerDied", { type = "death", t = 5001 })
ok(w0.active == active0 and #w0.samples == samples0 and #w0.deaths == deaths0, "engine off: stall bookkeeping idle")
-- /qm engine on plans in slices through Settings.
Bus.SetScheduler({ after = function(_, fn) frameQueue[#frameQueue + 1] = fn end, ticker = function() end,
                   work = function(step) frameQueue[#frameQueue + 1] = function() while step() do steps = steps + 1 end end end })
local l0, s0 = #lists, steps
boot.Publish("CommandRun", { name = "engine", args = "on", requestId = "cmd:5" })
ok(L.Settings.Get("optimizerEngine") == true and #lists == l0, "/qm engine on sets the setting and waits for its slices")
while #frameQueue > 0 do table.remove(frameQueue, 1)() end
ok(#lists == l0 + 1 and steps > s0 + 3, "/qm engine on hands the order over once the sliced plan lands")
Bus.SetScheduler(nil)
-- A new flight point replans.
local r0 = Opt.runs
data.Publish("TaxiLearned", { key = "char:1", faction = "A", level = 20, knownTaxi = { Goldshire = true } })
ok(Opt.runs == r0 + 1, "a new flight point replans")
boot.Publish("CommandRun", { name = "engine", args = "off", requestId = "cmd:6" })
-- Deaths older than an hour of active time are dropped.
local sw = St.New(Rules.Merge({}))
St.Death(sw)
sw.active = 4000
St.Death(sw)
ok(#sw.deaths == 1 and sw.deaths[1] == 4000, "deaths kept for one active hour")

-- Bare /qm engine only reports the state.
boot.Publish("CommandRun", { name = "engine", args = "on", requestId = "cmd:6b" })
local n0, c0 = #notices, #changed
boot.Publish("CommandRun", { name = "engine", requestId = "cmd:7" })
ok(L.Settings.Get("optimizerEngine") == true and #changed == c0, "bare /qm engine leaves the engine on")
ok(#notices == n0 + 1 and notices[#notices].lines[1]:match("^optimizer engine on"), "bare /qm engine prints the current state")
boot.Publish("CommandRun", { name = "engine", args = "off", requestId = "cmd:8" })
ok(L.Settings.Get("optimizerEngine") == false, "/qm engine off switches it off")
boot.Publish("CommandRun", { name = "engine", requestId = "cmd:9" })
ok(L.Settings.Get("optimizerEngine") == false and notices[#notices].lines[1]:match("^optimizer engine off"), "bare /qm engine leaves the engine off and says so")

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
