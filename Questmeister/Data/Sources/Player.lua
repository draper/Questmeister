-- Data/Sources/Player.lua: the player state the optimizer reads. Pure Lua 5.1, no game calls.
-- Reads through an injected api (Data/Game.lua passes the live one, tests pass a fake). Every
-- api function may be missing or fail; the state then carries what it could read.
local _, QM = ...
QM.Data = QM.Data or {}

local P = {}
QM.Data.Player = P

local function call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c = pcall(fn, ...)
    if ok then return a, b, c end
    return nil
end

local function num(v) return tonumber(v) end

local function truthy(v) return v == true or v == 1 end

-- QuestState rows from the quest log rows the legacy reader gives.
function P.QuestLog(rows)
    local out = {}
    for _, r in ipairs(type(rows) == "table" and rows or {}) do
        local id = type(r) == "table" and num(r.questID or r.id)
        if id and id > 0 then
            out[#out + 1] = {
                id = id, title = type(r.title) == "string" and r.title or nil, level = num(r.level),
                zone = type(r.zone) == "string" and r.zone or nil, logSlot = num(r.logSlot),
                isElite = r.isElite ~= nil and truthy(r.isElite) or nil, suggestedGroup = num(r.suggestedGroup),
                inLog = true, complete = r.isComplete ~= nil and truthy(r.isComplete) or nil,
                progress = type(r.objectives) == "table" and r.objectives or nil,
            }
        end
    end
    return out
end

-- Talent points per tree as "11/20/0".
function P.Talents(trees)
    if type(trees) ~= "table" or #trees == 0 then return nil end
    local parts = {}
    for i, t in ipairs(trees) do parts[i] = tostring(num(type(t) == "table" and t.points or t) or 0) end
    return table.concat(parts, "/")
end

-- The current target as { mobId, level, rank, dead }, or nil.
function P.Target(t)
    if type(t) ~= "table" then return nil end
    local out = { mobId = num(t.mobId), level = num(t.level), rank = type(t.rank) == "string" and t.rank or nil,
                  dead = t.dead == true or nil }
    if not (out.mobId or out.level) then return nil end
    return out
end

-- A PlayerState. abandoned is the list from Data/History.lua.
function P.Read(api, abandoned)
    api = type(api) == "table" and api or {}
    local completed = call(api.completed)
    local set = {}
    if type(completed) == "table" then
        for k, v in pairs(completed) do
            if v == true and type(k) == "number" then set[k] = true
            elseif type(v) == "number" then set[v] = true end
        end
    end
    local spot = call(api.spot)
    local zone = call(api.zone)
    local hearth = call(api.hearth)
    if type(hearth) == "table" then
        hearth = { home = type(hearth.home) == "string" and hearth.home or nil,
                   cooldown = math.max(0, num(hearth.cooldown) or 0) }
    else
        hearth = nil
    end
    return {
        key = tostring(call(api.key) or "unknown"),
        level = num(call(api.level)) or 1,
        xp = num(call(api.xp)), xpMax = num(call(api.xpMax)),
        position = type(spot) == "table" and spot or nil,
        zone = type(zone) == "string" and zone or nil,
        questLog = P.QuestLog(call(api.questLog)),
        completed = set,
        abandoned = type(abandoned) == "table" and abandoned or {},
        rested = num(call(api.rested)) or 0,
        freeBagSlots = num(call(api.freeBagSlots)),
        bagItems = (function() local b = call(api.bagItems) return type(b) == "table" and b or nil end)(),
        hearth = hearth,
        talents = P.Talents(call(api.talents)),
        target = P.Target(call(api.target)),
        at = num(call(api.now)),
    }
end
