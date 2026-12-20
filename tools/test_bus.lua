-- Tests for Core/Bus.lua and Core/Events.lua under plain Lua 5.1.
-- Usage: lua5.1 tools/test_bus.lua <repo>

local REPO = arg[1] or "."
local load = dofile(REPO .. "/tools/layers_load.lua")
local passed, failed = 0, 0

local function ok(cond, name)
    if cond then passed = passed + 1 io.write("PASS ", name, "\n")
    else failed = failed + 1 io.write("FAIL ", name, "\n") end
end

local function raises(fn, pattern)
    local good, err = pcall(fn)
    return not good and tostring(err):match(pattern) ~= nil
end

local QM = load(REPO)
local Bus, Events = QM.Bus, QM.Events
local P, L, D, B = Bus.Port("Presentation"), Bus.Port("Logic"), Bus.Port("Data"), Bus.Port("Boot")

-- Catalog
do
    local upper, lower, requests = 0, 0, {}
    for _, e in ipairs(Events.list) do
        if e.type == "request" then requests[e.name] = true end
    end
    local shapesOk, answersOk = true, true
    for _, e in ipairs(Events.list) do
        if e.from == "Data" or e.to == "Data" then lower = lower + 1 else upper = upper + 1 end
        if not (e.type == "request" or e.type == "result" or e.type == "notification") then shapesOk = false end
        if not (Events.layers[e.from] and Events.layers[e.to]) or e.from == e.to then shapesOk = false end
        if (e.from == "Presentation" and e.to == "Data") or (e.from == "Data" and e.to == "Presentation") then shapesOk = false end
        if e.type == "result" and #e.answers == 0 then answersOk = false end
        if e.type ~= "result" and #e.answers > 0 then answersOk = false end
        for _, name in ipairs(e.answers) do
            if not requests[name] then answersOk = false end
        end
    end
    ok(#Events.list == 86, "catalog lists 86 events (" .. #Events.list .. ")")
    ok(upper == 35 and lower == 51, "35 Presentation-Logic and 51 Logic-Data events")
    ok(shapesOk, "every event has a valid type and neighbouring layers")
    ok(answersOk, "every result answers at least one request, and only requests")
    ok(Events.byName.QuestSelected.answers[1] == "QuestSelect", "QuestSelected answers QuestSelect")
    ok(Events.byName.AddonInit.from == "Boot" and Events.byName.CommandRun.from == "Boot", "AddonInit and CommandRun come from Boot")
end

-- Order and unsubscribe
do
    Bus.Reset()
    local seen = {}
    L.Subscribe("QuestSelect", function() seen[#seen + 1] = "a" end)
    local tb = L.Subscribe("QuestSelect", function() seen[#seen + 1] = "b" end)
    L.Subscribe("QuestSelect", function() seen[#seen + 1] = "c" end)
    P.Publish("QuestSelect", { questId = 1 })
    ok(table.concat(seen) == "abc", "handlers run in subscription order")
    L.Unsubscribe(tb)
    seen = {}
    P.Publish("QuestSelect", { questId = 1 })
    ok(table.concat(seen) == "ac", "unsubscribed handler no longer runs")
    ok(P.Publish("QuestHide", { questId = 1 }) == true, "publish with no subscriber is delivered (to nobody)")
end

-- Synchronous delivery
do
    Bus.Reset()
    local got
    L.Subscribe("QuestSelect", function(ref) L.Publish("QuestSelected", { questId = ref.questId }) end)
    P.Subscribe("QuestSelected", function(res) got = res end)
    P.Publish("QuestSelect", { questId = 7 })
    ok(got and got.questId == 7, "result is delivered before Publish returns")
end

-- pcall isolation
do
    Bus.Reset()
    local ran = false
    L.Subscribe("QuestSelect", function() error("boom") end)
    L.Subscribe("QuestSelect", function() ran = true end)
    local delivered = P.Publish("QuestSelect", { questId = 1 })
    ok(delivered and ran, "a failing handler does not stop the next one")
    ok(Bus.errors == 1 and tostring(Bus.lastError):match("QuestSelect: .*boom") ~= nil, "handler error recorded in lastError")
end

-- Depth guard
do
    Bus.Reset()
    local selects, lastReturn = 0, nil
    L.Subscribe("QuestSelect", function(ref) selects = selects + 1 L.Publish("QuestSelected", { questId = ref.questId }) end)
    P.Subscribe("QuestSelected", function(res)
        local r1, r2 = P.Publish("QuestSelect", { questId = res.questId })
        if r1 == false then lastReturn = r2 end
    end)
    P.Publish("QuestSelect", { questId = 1 })
    ok(selects == 4, "event loop stops at depth 8 (" .. selects .. " selects)")
    ok(Bus.dropped == 1 and lastReturn == "dropped", "dropped publish counted and returns false, dropped")
    ok(tostring(Bus.lastError):match("^dropped at depth 8: QuestSelect") ~= nil, "dropped publish logged in lastError")
    ok(Bus.depth == 0 and #Bus.open == 0, "depth and open requests return to zero")
end

-- requestId echo and ok/error
do
    Bus.Reset()
    local got, inner
    L.Subscribe("QuestSelect", function(ref)
        L.Publish("QuestRead", { questId = ref.questId, requestId = "L1" })
        if ref.questId == 2 then L.Publish("QuestSelected", { ok = false, error = "hidden" })
        else L.Publish("QuestSelected", { questId = ref.questId }) end
    end)
    D.Subscribe("QuestRead", function() D.Publish("QuestLoaded", { quests = {} }) end)
    L.Subscribe("QuestLoaded", function(res) inner = res end)
    P.Subscribe("QuestSelected", function(res) got = res end)
    P.Publish("QuestSelect", { questId = 1, requestId = "r1" })
    ok(got.requestId == "r1" and got.ok == true, "result echoes the request's requestId and ok = true")
    ok(inner.requestId == "L1" and inner.ok == true, "nested result echoes its own request's requestId")
    P.Publish("QuestSelect", { questId = 2, requestId = "r2" })
    ok(got.requestId == "r2" and got.ok == false and got.error == "hidden", "error result keeps ok = false and error")
    P.Publish("QuestSelect", { questId = 3 })
    ok(got.requestId == nil and got.ok == true, "no requestId when the request had none")
    local explicit
    P.Subscribe("QuestSelected", function(res) explicit = res end)
    L.Publish("QuestSelected", { requestId = "x9" })
    ok(explicit.requestId == "x9", "an explicit requestId is kept")
    local stopped
    P.Subscribe("RouteStopped", function(res) stopped = res end)
    L.Subscribe("RouteStop", function() L.Publish("RouteStopped") end)
    P.Publish("RouteStop")
    ok(type(stopped) == "table" and stopped.ok == true, "a result with no payload still carries ok")
end

-- Catalog enforcement
do
    Bus.Reset()
    ok(raises(function() P.Publish("QuestPicked", {}) end, "unknown event QuestPicked"), "unknown event name raises on publish")
    ok(raises(function() L.Subscribe("QuestPicked", print) end, "unknown event"), "unknown event name raises on subscribe")
    ok(raises(function() P.Publish("QuestSelected", {}) end, "Presentation may not publish QuestSelected"), "wrong publisher layer raises")
    ok(raises(function() D.Subscribe("QuestSelect", print) end, "Data may not subscribe to QuestSelect"), "wrong subscriber layer raises")
    ok(raises(function() P.Publish("QuestRead", {}) end, "may not publish"), "Presentation cannot skip Logic to reach Data")
    ok(raises(function() D.Publish("QuestSelected", {}) end, "may not publish"), "Data cannot publish to Presentation")
    ok(raises(function() Bus.Publish("Game", "QuestSelect", {}) end, "unknown layer"), "unknown layer raises")
    ok(B.Publish("AddonInit") == true, "Boot publishes AddonInit")
    L.Subscribe("QuestSelect", function() L.Publish("QuestRead", nil) P.Publish("QuestRead", {}) end)
    P.Publish("QuestSelect", { questId = 1 })
    ok(tostring(Bus.lastError):match("Presentation may not publish QuestRead") ~= nil, "a wrong publish inside a handler is recorded, not lost")
end

-- PublishSoon through the injected scheduler
do
    Bus.Reset()
    Bus.SetScheduler(nil)
    ok(raises(function() D.PublishSoon("QuestLogChanged", {}) end, "SetScheduler"), "PublishSoon without a scheduler raises")
    local queue, delays = {}, {}
    Bus.SetScheduler({
        after = function(secs, fn) delays[#delays + 1] = secs queue[#queue + 1] = fn end,
        ticker = function() end,
    })
    local got = {}
    L.Subscribe("QuestLogChanged", function(log) got[#got + 1] = log.n end)
    D.PublishSoon("QuestLogChanged", { n = 1 })
    D.PublishSoon("QuestLogChanged", { n = 2 })
    D.PublishSoon("QuestLogChanged", { n = 3 })
    ok(#got == 0 and #queue == 1 and delays[1] == 0.3, "burst waits for one scheduled call of 0.3 s")
    queue[1]()
    ok(#got == 1 and got[1] == 3, "one publish with the newest payload")
    D.PublishSoon("QuestLogChanged", { n = 4 }, 1)
    ok(#queue == 2 and delays[2] == 1, "next burst schedules again with its own delay")
end

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
