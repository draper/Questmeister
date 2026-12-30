-- Questmeister Routing.lua.
local _, QM = ...
local log, pcallVal, public, settingOn = QM.log, QM.pcallVal, QM.public, QM.settingOn

-- Native routing helpers and Questmeister.RouteTo entry point.
-- Questmeister.RouteTo(map, x, y[, title])
-- Questmeister.RouteTo({ map =, x =, y =, title =, kind = })
-- Questmeister.RouteTo({ { map =, x =, y = }, ... })
-- Questmeister.RouteTo(questID)
-- x, y are 0-1 map fractions. Values above 1 are treated as 0-100 percentages.

local function asNumber(v)
    v = public(v)
    if type(v) ~= "number" or v ~= v or math.abs(v) == math.huge then
        return nil
    end
    return v
end

local function normalizePoint(map, x, y)
    map, x, y = asNumber(map), asNumber(x), asNumber(y)
    if not map or not x or not y then
        return nil
    end
    if map <= 0 or map % 1 ~= 0 then
        return nil
    end
    if x > 1 or y > 1 then
        x, y = x / 100, y / 100
    end
    if x < 0 or x > 1 or y < 0 or y > 1 then
        return nil
    end
    return map, x, y
end

local function firstId(list)
    if type(list) ~= "table" then
        return nil
    end
    for i, id in ipairs(list) do
        id = asNumber(id)
        if id then
            return id
        end
    end
    for id in pairs(list) do
        id = asNumber(id)
        if id then
            return id
        end
    end
    return nil
end

-- Giver stop from our own compiled tables (nil when no verified giver spot exists).
local function questGiverStop(questID)
    questID = asNumber(questID)
    if not questID then
        return nil
    end
    local Own = QM.Data and QM.Data.Own
    return Own and Own.GiverStop and Own.GiverStop(questID) or nil
end

local function pointFromTable(t)
    if type(t) ~= "table" then
        return nil
    end
    local map, x, y = normalizePoint(t.map or t.uiMapID or t.mapID, t.x, t.y)
    if not map then
        return nil
    end
    local title = public(t.title or t.name)
    if type(title) ~= "string" then
        title = nil
    end
    local kind = public(t.kind)
    if type(kind) ~= "string" then
        kind = nil
    end
    local quest = asNumber(t.quest or t.questID or t.questId)
    local verb = public(t.verb)
    if type(verb) ~= "string" then
        verb = nil
    end
    return { map = map, x = x, y = y, title = title, kind = kind, quest = quest, verb = verb }
end

local function resolveStops(a, b, c, d)
    if type(a) == "number" and b == nil and c == nil then
        local stop = questGiverStop(a)
        if stop then
            return { stop }
        end
        return nil
    end
    if type(a) == "number" then
        local map, x, y = normalizePoint(a, b, c)
        if not map then
            return nil
        end
        local title = public(d)
        if type(title) ~= "string" then
            title = nil
        end
        return { { map = map, x = x, y = y, title = title } }
    end
    if type(a) ~= "table" then
        return nil
    end
    local questID = a.questID or a.questId or a.quest
    if questID ~= nil and a.map == nil and a.x == nil then
        local stop = questGiverStop(questID)
        if stop then
            return { stop }
        end
        return nil
    end
    local one = pointFromTable(a)
    if one then
        return { one }
    end
    if a[1] ~= nil then
        local stops = {}
        for _, item in ipairs(a) do
            if type(item) == "number" then
                local stop = questGiverStop(item)
                if not stop then
                    return nil
                end
                stops[#stops + 1] = stop
            else
                local stop = pointFromTable(item)
                if not stop then
                    return nil
                end
                stops[#stops + 1] = stop
            end
        end
        if #stops > 0 then
            return stops
        end
    end
    return nil
end

Questmeister = Questmeister or {}

local function stopWhy(a)
    if type(a) ~= "table" then
        return "no map or coordinates for that stop"
    end
    local questID = a.questID or a.questId or a.quest
    if questID ~= nil and a.map == nil and a.x == nil and a[1] == nil then
        return "no giver location for quest " .. tostring(questID)
    end
    local list = a[1] ~= nil and a or { a }
    for _, item in ipairs(list) do
        if type(item) == "table" then
            local map = item.map or item.uiMapID or item.mapID
            if map == nil or item.x == nil or item.y == nil then
                return "no map or coordinates for " .. tostring(item.title or item.name or "that stop")
            end
        elseif type(item) == "number" then
            return "no giver location for quest " .. tostring(item)
        end
    end
    return "no map or coordinates for that stop"
end

local function routeToInner(a, b, c, d)
    local stops = resolveStops(a, b, c, d)
    if not stops or #stops == 0 then
        return nil, stopWhy(a)
    end
    local nav = QM.NAV
    if nav and nav.G and type(nav.G.Start) == "function" then
        local first = stops[1]
        local stage = "quest"
        if first.verb == "pickup" or first.kind == "pick" then
            stage = "pickup"
        elseif first.verb == "turnin" or first.kind == "turn" then
            stage = "turnin"
        end
        local started, why = nav.G.Start(stops, {
            num = 1, title = first.title, stage = stage, qid = first.quest,
        })
        if started then
            if nav.PK and nav.PK.hookMap then
                nav.PK.hookMap()
            end
            if nav.PK and nav.PK.Draw then
                nav.PK.Draw()
            end
            return true
        end
        return false, tostring(why or "the guide could not start that route")
    end
    if nav and nav.PK and type(nav.PK.RouteToSpot) == "function" and #stops == 1 then
        local s = stops[1]
        local ok = nav.PK.RouteToSpot(s.map, s.x, s.y, s.title)
        if ok then
            return true
        end
        return false, "could not route to that spot"
    end
    return nil, "native navigation is not ready"
end



-- Shared with the files after this one in the TOC (split plumbing, not an API).
QM.asNumber = asNumber
QM.firstId = firstId
QM.normalizePoint = normalizePoint
QM.questGiverStop = questGiverStop

-- Runs fn as the entry point named by from, unless an outer entry point is
-- already running. Only the outermost entry point commits the owner.
local function asEntry(nav, from, fn, ...)
    if not nav then
        return fn(...)
    end
    local outer = nav.routeFrom
    local mine = outer == nil
    if mine then
        nav.routeFrom = from
    end
    local ok, a, b = pcall(fn, ...)
    if mine then
        nav.routeFrom = outer
        if nav.RouteCommit then
            nav.RouteCommit(from, ok and a == true)
        end
    end
    if not ok then
        error(a, 0)
    end
    return a, b
end
QM.asEntry = asEntry

function Questmeister.RouteTo(a, b, c, d)
    -- A direct call is the player asking for a route. Guide me and the merged
    -- trip set routeFrom before they call, so their routes keep their owner.
    return asEntry(QM.NAV, "player", routeToInner, a, b, c, d)
end

Questmeister.RouteToQuestGiver = Questmeister.RouteTo
