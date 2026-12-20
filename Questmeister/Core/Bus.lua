-- Core/Bus.lua: synchronous publish/subscribe between layers, checked against Core/Events.lua.
-- Pure Lua 5.1: no game calls. Timers come from an injected scheduler { after, ticker }.
--
--   local port = QM.Bus.Port("Logic")
--   port.Subscribe("QuestSelect", function(ref) ... end)
--   port.Publish("QuestSelected", route)
--
-- Every publish and subscribe names its layer, and the bus raises when the event is unknown or
-- the catalog does not list that layer as its publisher or subscriber. Handlers run in pcall,
-- in subscription order; an error in one is recorded and the rest still run. A result with no
-- requestId gets the one from the request it answers, and ok = true unless it says otherwise.
local _, QM = ...

local Bus = {
    subs = {},         -- event name -> list of { name, layer, fn }
    depth = 0,
    maxDepth = 8,      -- deeper publishes are dropped, guarding against event loops
    dropped = 0,       -- publishes dropped by the depth guard
    errors = 0,        -- handler errors, the last one in lastError
    lastError = nil,
    open = {},         -- requests being delivered, innermost last: { name, requestId }
    soon = {},         -- PublishSoon payloads waiting for the scheduler
    scheduler = nil,
    validate = nil,    -- optional function(entry, payload) -> ok, err; tests check payload shapes
}
QM.Bus = Bus

local function entry(name, layer, role)
    local events = QM.Events
    local e = events and events.byName[name]
    if not e then error("unknown event " .. tostring(name), 3) end
    if not (events.layers[layer]) then error("unknown layer " .. tostring(layer), 3) end
    if e[role] ~= layer then
        error(layer .. " may not " .. (role == "from" and "publish " or "subscribe to ") .. name, 3)
    end
    return e
end

local function record(message)
    Bus.errors = Bus.errors + 1
    Bus.lastError = message
end

function Bus.SetScheduler(scheduler)
    Bus.scheduler = scheduler
end

function Bus.Subscribe(layer, name, fn)
    entry(name, layer, "to")
    assert(type(fn) == "function", "handler must be a function")
    local list = Bus.subs[name] or {}
    Bus.subs[name] = list
    local token = { name = name, layer = layer, fn = fn }
    list[#list + 1] = token
    return token
end

function Bus.Unsubscribe(token)
    local list = token and Bus.subs[token.name]
    for i = #(list or {}), 1, -1 do
        if list[i] == token then table.remove(list, i) end
    end
end

-- The requestId of the innermost open request this result answers.
local function echoedId(e)
    for i = #Bus.open, 1, -1 do
        local req = Bus.open[i]
        for _, name in ipairs(e.answers) do
            if req.name == name then return req.requestId end
        end
    end
    return nil
end

-- Returns true when delivered, or false and "dropped" when the depth guard stopped it.
function Bus.Publish(layer, name, payload)
    local e = entry(name, layer, "from")
    if e.type == "result" then
        payload = payload or {}
        if payload.requestId == nil then payload.requestId = echoedId(e) end
        if payload.ok == nil then payload.ok = payload.error == nil end
    end
    if Bus.validate then
        local good, err = Bus.validate(e, payload)
        if not good then error(name .. " payload: " .. tostring(err), 2) end
    end
    if Bus.depth >= Bus.maxDepth then
        Bus.dropped = Bus.dropped + 1
        record("dropped at depth " .. Bus.maxDepth .. ": " .. name)
        return false, "dropped"
    end
    local isRequest = e.type == "request"
    if isRequest then
        Bus.open[#Bus.open + 1] = { name = name, requestId = payload and payload.requestId }
    end
    Bus.depth = Bus.depth + 1
    local list = Bus.subs[name]
    if list then
        for _, token in ipairs({ unpack(list) }) do
            local ok, err = pcall(token.fn, payload)
            if not ok then record(name .. ": " .. tostring(err)) end
        end
    end
    Bus.depth = Bus.depth - 1
    if isRequest then Bus.open[#Bus.open] = nil end
    return true
end

-- Coalesces a burst into one publish after secs (default 0.3); the newest payload wins, so
-- coalesced notifications must carry the full state.
function Bus.PublishSoon(layer, name, payload, secs)
    entry(name, layer, "from")
    local key = layer .. ":" .. name
    if Bus.soon[key] then Bus.soon[key].payload = payload return end
    assert(Bus.scheduler, "Bus.PublishSoon needs Bus.SetScheduler first")
    Bus.soon[key] = { payload = payload }
    Bus.scheduler.after(secs or 0.3, function()
        local waiting = Bus.soon[key]
        Bus.soon[key] = nil
        Bus.Publish(layer, name, waiting.payload)
    end)
end

-- A layer's view of the bus, so call sites do not repeat the layer name.
function Bus.Port(layer)
    return {
        layer = layer,
        Publish = function(name, payload) return Bus.Publish(layer, name, payload) end,
        PublishSoon = function(name, payload, secs) return Bus.PublishSoon(layer, name, payload, secs) end,
        Subscribe = function(name, fn) return Bus.Subscribe(layer, name, fn) end,
        Unsubscribe = Bus.Unsubscribe,
    }
end

-- Clears subscriptions and counters (tests and a full restart of the layers).
function Bus.Reset()
    Bus.subs, Bus.open, Bus.soon = {}, {}, {}
    Bus.depth, Bus.dropped, Bus.errors, Bus.lastError = 0, 0, 0, nil
    Bus.validate = nil
end
