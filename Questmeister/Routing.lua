-- Questmeister Routing.lua (moved from GrokbotConnect.lua 0.6.10 lines 1365-1629; names changed and split edits listed in README).
local _, QM = ...
local log, pcallVal, public, settingOn = QM.log, QM.pcallVal, QM.public, QM.settingOn

-- Shortest Path Forever integration. Does not modify that addon.
-- Questmeister.RouteTo(map, x, y[, title])
-- Questmeister.RouteTo({ map =, x =, y =, title =, kind = })
-- Questmeister.RouteTo({ { map =, x =, y = }, ... })  -- NavigateRoute
-- Questmeister.RouteTo(questID)  -- quest giver via Questie, if Questie is loaded
-- x, y are 0-1 map fractions. Values above 1 are treated as 0-100 percentages.
-- No-ops silently when the toggle is off, the API is missing, or the place cannot be resolved.
local SPF_OWNER = "Questmeister"

local function spfApi()
    if not settingOn("shortestPathIntegration", false) then
        return nil
    end
    local addon = rawget(_G, "ShortestPathForever")
    if type(addon) ~= "table" then
        return nil
    end
    local api = addon.API
    if type(api) ~= "table" then
        return nil
    end
    if type(api.Navigate) ~= "function" and type(api.NavigateRoute) ~= "function" then
        return nil
    end
    return api
end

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

local function spawnStop(spawns, title)
    if type(spawns) ~= "table" then
        return nil
    end
    local loader = rawget(_G, "QuestieLoader")
    if type(loader) ~= "table" or type(loader.ImportModule) ~= "function" then
        return nil
    end
    local okZ, ZoneDB = pcall(loader.ImportModule, loader, "ZoneDB")
    if not okZ or type(ZoneDB) ~= "table" or type(ZoneDB.GetUiMapIdByAreaId) ~= "function" then
        return nil
    end
    for areaId, points in pairs(spawns) do
        areaId = asNumber(areaId)
        if areaId and type(points) == "table" then
            local uiMap = pcallVal(ZoneDB.GetUiMapIdByAreaId, ZoneDB, areaId)
            uiMap = asNumber(uiMap)
            local pt = points[1]
            if type(pt) == "table" then
                local map, x, y = normalizePoint(uiMap, pt[1], pt[2])
                if map then
                    return { map = map, x = x, y = y, title = title }
                end
            end
        end
    end
    return nil
end

local function questGiverStop(questID)
    questID = asNumber(questID)
    if not questID then
        return nil
    end
    local loader = rawget(_G, "QuestieLoader")
    if type(loader) ~= "table" or type(loader.ImportModule) ~= "function" then
        return nil
    end
    local okDB, QuestieDB = pcall(loader.ImportModule, loader, "QuestieDB")
    if not okDB or type(QuestieDB) ~= "table" then
        return nil
    end
    local startedBy = pcallVal(QuestieDB.QueryQuestSingle, questID, "startedBy")
    if type(startedBy) ~= "table" then
        return nil
    end
    local npcId = firstId(startedBy[1])
    if npcId and type(QuestieDB.QueryNPCSingle) == "function" then
        local name = public(pcallVal(QuestieDB.QueryNPCSingle, npcId, "name"))
        local title = type(name) == "string" and name ~= "" and name or ("Quest " .. tostring(questID))
        local stop = spawnStop(pcallVal(QuestieDB.QueryNPCSingle, npcId, "spawns"), title)
        if stop then
            return stop
        end
    end
    local objId = firstId(startedBy[2])
    if objId and type(QuestieDB.QueryObjectSingle) == "function" then
        local name = public(pcallVal(QuestieDB.QueryObjectSingle, objId, "name"))
        local title = type(name) == "string" and name ~= "" and name or ("Quest " .. tostring(questID))
        local stop = spawnStop(pcallVal(QuestieDB.QueryObjectSingle, objId, "spawns"), title)
        if stop then
            return stop
        end
    end
    return nil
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
    return { map = map, x = x, y = y, title = title, kind = kind }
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

function Questmeister.RouteTo(a, b, c, d)
    local api = spfApi()
    if not api then
        return nil, "Shortest Path Forever is not loaded, or it has no Navigate API."
    end
    local stops = resolveStops(a, b, c, d)
    if not stops or #stops == 0 then
        return nil, "no stop to route"
    end
    -- NavigateRoute with explicit options. API.Navigate calls assert(Input.RouteOptions())
    -- with no table, and a refused or errored call used to look like a silent no-op.
    local ok, accepted, extra
    if type(api.NavigateRoute) == "function" then
        ok, accepted, extra = pcall(api.NavigateRoute, SPF_OWNER, stops, {
            policy = "normal",
            stopMarkers = true,
            fadeLaterLegs = true,
            tourLine = false,
            loop = false,
        })
    elseif #stops == 1 and type(api.Navigate) == "function" then
        local s = stops[1]
        ok, accepted, extra = pcall(api.Navigate, SPF_OWNER, s.map, s.x, s.y, s.title, s.kind)
    else
        return nil, "Shortest Path Forever has no Navigate API."
    end
    if not ok then
        local err = tostring(accepted)
        print("|cff88ccffQuestmeister|r Shortest Path Forever Navigate error: " .. err)
        return nil, "Shortest Path Forever Navigate error: " .. err
    end
    log("Shortest Path Forever Navigate map=" .. tostring(stops[1].map) .. " accepted=" .. tostring(accepted))
    if accepted then
        return true
    end
    local why = "Shortest Path Forever did not accept that route"
    if InCombatLockdown and InCombatLockdown() then
        why = why .. " (it refuses Navigate while you are in combat)"
    elseif extra ~= nil then
        why = why .. " (" .. tostring(extra) .. ")"
    else
        why = why .. " (not in combat; check that its journey/arrow is enabled and you are in the world)"
    end
    return false, why
end

Questmeister.RouteToQuestGiver = Questmeister.RouteTo


-- Shared with the files after this one in the TOC (split plumbing, not an API).
QM.SPF_OWNER = SPF_OWNER
QM.asNumber = asNumber
QM.firstId = firstId
QM.normalizePoint = normalizePoint
QM.questGiverStop = questGiverStop
QM.spawnStop = spawnStop
QM.spfApi = spfApi
