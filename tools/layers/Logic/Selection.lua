-- Logic/Selection.lua: a quest click, end to end. QuestSelect asks Data for the quest, the
-- player and the quest log, checks the quest, and answers with QuestSelected: a CandidateList
-- when the route picker is on, or the best Route when it is off. RoutePlan plans one candidate.
local _, QM = ...
local Logic = QM.Logic or {}
QM.Logic = Logic

local Selection = { MAX_CANDIDATES = 5, last = nil }
Logic.Selection = Selection

local function fail(code, questId, extra)
    local t = extra or {}
    t.questId = questId
    return QM.Entities.Fail(code, t)
end

local function stateOf(log, questId)
    for _, s in ipairs(log.states or {}) do
        if s.id == questId then return s end
    end
    return nil
end

local function actorsById(data)
    local byId = {}
    for _, a in ipairs(data.actors or {}) do byId[a.id] = a end
    return byId
end

-- Where the player should go next: givers before accepting, objectives while questing,
-- the turn-in once complete (or when no objective has a known place).
local function targets(quest, state, actors)
    local list = {}
    local function addActors(ids, verb)
        for _, id in ipairs(ids or {}) do
            local actor = actors[id]
            for _, loc in ipairs(actor and actor.spawns or {}) do
                list[#list + 1] = { location = loc, label = verb .. " " .. (actor.name or id) }
            end
        end
    end
    if not (state and state.inLog) then
        addActors(quest.starters, "Pick up from")
    elseif not state.complete then
        local done = {}
        for _, p in ipairs(state.progress or {}) do
            if p.done then done[p.logNo] = true end
        end
        for _, o in ipairs(quest.objectives or {}) do
            if not done[o.logNo or o.n] then
                for _, loc in ipairs(o.locations or {}) do
                    list[#list + 1] = { location = loc, label = o.text or ("Objective " .. o.n) }
                end
            end
        end
    end
    if #list == 0 and state and state.inLog then addActors(quest.finishers, "Turn in to") end
    return list
end

-- Everything a selection needs, or a failed result.
local function gather(port, questId)
    local data = Logic.Ask(port, "QuestRead", "QuestLoaded", { questId = questId })
    if not data.ok then return fail(data.error, questId) end
    local quest = data.quests[1]
    if not quest or quest.id ~= questId then return fail("not-found", questId) end
    local player = Logic.Ask(port, "PlayerRead", "PlayerLoaded")
    if not player.ok then return fail(player.error, questId) end
    local log = Logic.Ask(port, "QuestLogRead", "QuestLogLoaded")
    if not log.ok then return fail(log.error, questId) end
    local state = stateOf(log, questId)
    local eligible, reason = Logic.Eligible.Check(quest, player, state)
    if not eligible then return fail("not-eligible", questId, { reason = reason }) end
    if not player.pos then return fail("no-route", questId) end
    local routes = {}
    for _, t in ipairs(targets(quest, state, actorsById(data))) do
        local route = Logic.Router.Straight(player.pos, t.location, t.label)
        if route then
            route.location = t.location
            routes[#routes + 1] = route
        end
    end
    if #routes == 0 then return fail("no-route", questId) end
    table.sort(routes, function(a, b)
        if (a.yards or math.huge) ~= (b.yards or math.huge) then return (a.yards or math.huge) < (b.yards or math.huge) end
        return a.mapDistance < b.mapDistance
    end)
    return { ok = true, quest = quest, state = state, routes = routes }
end

-- The Route entity for one planned route.
local function routeOf(sel, route)
    return {
        questId = sel.quest.id, mode = route.mode, points = route.points, aim = route.aim,
        yards = route.yards, minutes = route.minutes, flagged = false, step = route.step,
        row = Logic.Render.Row(sel.quest, sel.state, route),
    }
end

local function candidatesOf(sel)
    local list = {}
    for n = 1, math.min(#sel.routes, Selection.MAX_CANDIDATES) do
        local r = sel.routes[n]
        list[n] = { n = n, label = r.step.text, points = r.points, location = r.location, yards = r.yards }
    end
    return { questId = sel.quest.id, candidates = list, row = Logic.Render.Row(sel.quest, sel.state, sel.routes[1]) }
end

-- Checks a request and gathers its selection; returns the selection or a failed result.
local function select(port, req, shape)
    if not QM.Entities.Check(shape, req) then
        return fail("bad-request", type(req) == "table" and type(req.questId) == "number" and req.questId or nil)
    end
    if Logic.Hidden.Is(req.questId) then return fail("hidden", req.questId) end
    local sel = gather(port, req.questId)
    if sel.ok then Selection.last = sel end
    return sel
end

function Selection.Start(port)
    port.Subscribe("QuestSelect", function(ref)
        local sel = select(port, ref, "QuestRef")
        if not sel.ok then port.Publish("QuestSelected", sel) return end
        if Logic.Settings.Get("pickerMode") then
            port.Publish("QuestSelected", candidatesOf(sel))
        else
            port.Publish("QuestSelected", routeOf(sel, sel.routes[1]))
        end
    end)

    port.Subscribe("RouteCandidatesPlan", function(ref)
        local sel = select(port, ref, "QuestRef")
        port.Publish("RouteCandidatesPlanned", sel.ok and candidatesOf(sel) or sel)
    end)

    -- Plans the picked candidate, or the best route when candidate is nil.
    port.Subscribe("RoutePlan", function(req)
        local sel = Selection.last
        if not (sel and type(req) == "table" and sel.quest.id == req.questId) then
            sel = select(port, req, "RouteRequest")
        elseif not QM.Entities.Check("RouteRequest", req) then
            sel = fail("bad-request", req.questId)
        end
        if not sel.ok then port.Publish("RoutePlanned", sel) return end
        local n = req.candidate or 1
        local route = n <= Selection.MAX_CANDIDATES and sel.routes[n]
        if not route then port.Publish("RoutePlanned", fail("bad-request", req.questId)) return end
        port.Publish("RoutePlanned", routeOf(sel, route))
    end)
end
