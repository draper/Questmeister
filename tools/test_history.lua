-- Play log: monotonic progress, the share-time split fix, the event list and abandoned quests.
-- Usage: lua5.1 tools/<this file> <repo>

local REPO = arg[1] or "."
local passed, failed = 0, 0
local function ok(cond, name)
    if cond then passed = passed + 1 io.write("PASS ", name, "\n")
    else failed = failed + 1 io.write("FAIL ", name, "\n") end
end
local load = dofile(REPO .. "/tools/layers_load.lua")
local QM = load(REPO)
local E, Bus = QM.Entities, QM.Bus

local H = QM.Data.History
local function near(a, b) return type(a) == "number" and math.abs(a - b) < 1e-6 end

-- Progress: first reads set a baseline, nil reads and drops never count.
local best = {}
ok(H.Progress(best, { 0, 0, n = 2 }) == false, "first read is a baseline, not progress")
ok(H.Progress(best, { nil, nil, n = 2 }) == false, "a missing read is not progress")
ok(H.Progress(best, { 1, 0, n = 2 }) == true and best[1] == 1, "a count that rises is progress")
ok(H.Progress(best, { 0, 0, n = 2 }) == false, "a drop is not progress")
ok(H.Progress(best, { 1, 0, n = 2 }) == false, "coming back to the best is not progress again")
ok(H.Progress(best, { 1, 0, done = 1, n = 2 }) == false, "first complete flag is a baseline")

-- Split: every active quest gets time.
local s = H.Split(10, { { id = 1, rose = true }, { id = 2 }, { id = 3 } })
ok(near(s[1], 7.5) and near(s[2], 1.25) and near(s[3], 1.25), "progress tick: 75% to the risers, 25% to the rest")
s = H.Split(9, { { id = 1 }, { id = 2 }, { id = 3 } })
ok(near(s[1], 3) and near(s[2], 3) and near(s[3], 3), "no progress: even split, complete quests too")
s = H.Split(8, { { id = 1, rose = true }, { id = 2, rose = true } })
ok(near(s[1], 4) and near(s[2], 4), "all rose: even split")
ok(next(H.Split(0, { { id = 1 } })) == nil and next(H.Split(5, {})) == nil, "no time or no quests: nothing")

-- Replay of the old bug: one quest's read flaps every tick while two others sit still, one with
-- no objectives. The old rule gave the flapper everything; now every quest ends with time.
local reads = { { 0 }, { 3 }, { 0 }, { 3 }, { 0 }, { 3 } }
local share, bests = { 0, 0, 0 }, { {}, {}, {} }
for _, r in ipairs(reads) do
    local list = {
        { id = 1, rose = H.Progress(bests[1], { r[1], n = 1 }) },
        { id = 2, rose = H.Progress(bests[2], { 2, n = 1 }) },
        { id = 3, rose = H.Progress(bests[3], { n = 0 }) },
    }
    for id, secs in pairs(H.Split(5, list)) do share[id] = share[id] + secs end
end
ok(share[2] > 0 and share[3] > 0, "a still quest and a no-objective quest both get share time")
ok(near(share[1] + share[2] + share[3], 30), "the split hands out the whole time")
ok(share[1] < 30 * 0.5, "a flapping read does not take the whole tick (" .. share[1] .. ")")

-- Events.
local store = H.Attach({})
ok(type(store.events) == "table" and type(store.abandoned) == "table", "attach makes the lists")
ok(H.Record(store, { t = 1, type = "kill" }) and not H.Record(store, { t = 1, type = "dance" }), "known event types only")
local cap = H.EVENT_CAP
H.EVENT_CAP = 20
for i = 1, 30 do H.Record(store, { t = i, type = "pos", x = 0.1, y = 0.1 }) end
ok(#store.events <= 20 and store.events[#store.events].t == 30, "list trims the oldest when full (" .. #store.events .. ")")
H.EVENT_CAP = cap
ok(E.Check("SessionEvent", { t = 5, type = "kill", char = "A-R", mobId = 1, mobLevel = 20, rank = "elite", xp = 90 }), "kill fits SessionEvent")
ok(not E.Check("SessionEvent", { t = 5, type = "kill", step = 3 }), "SessionEvent refuses unknown fields")

-- Position thinning.
local last = { t = 0, uiMapId = 1, x = 0.5, y = 0.5 }
ok(not H.KeepPosition(last, { t = 2, uiMapId = 1, x = 0.6, y = 0.5 }), "too soon: dropped")
ok(not H.KeepPosition(last, { t = 10, uiMapId = 1, x = 0.5001, y = 0.5 }), "standing still: dropped")
ok(H.KeepPosition(last, { t = 10, uiMapId = 1, x = 0.51, y = 0.5 }), "moved: kept")
ok(H.KeepPosition(last, { t = 10, uiMapId = 2, x = 0.5, y = 0.5 }), "new map: kept")
ok(H.KeepPosition(nil, { t = 1, x = 0.1, y = 0.1 }) and not H.KeepPosition(nil, { t = 1 }), "first fix kept, no fix dropped")

-- Abandoned quests per character.
H.Abandon(store, "A-R", 10)
H.Abandon(store, "A-R", 11)
H.Abandon(store, "A-R", 10)
local ab = H.Abandoned(store, "A-R")
ok(#ab == 2 and ab[2] == 10, "abandoned list keeps one entry per quest, newest last")
H.Unabandon(store, "A-R", 10)
ok(#H.Abandoned(store, "A-R") == 1 and #H.Abandoned(store, "B-R") == 0, "accepting again clears it; other characters empty")

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
