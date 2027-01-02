-- Data/Data.lua: the Data tier's bus port for the optimizer. Pure Lua 5.1, no game calls.
-- Answers QuestFactsRead, PlayerStateRead, RatesRead and GuidePicksRead, and turns play log
-- entries into notifications (TelemetryRecorded plus PlayerDied, PlayerRevived, MobKilled,
-- ZoneEntered and XpGained). It also answers QuestCandidatesRead with the quests in reach and
-- stamps world positions on the places it hands out, when the game edge can give them.
-- Data/Game.lua starts it with the live sources; tests pass fakes:
--   QM.Data.Port.Start({ feed = ..., playerApi = ..., store = ..., charKey = function() end,
--                        candidates = function() end, world = function(uiMapId, x, y) end })
local _, QM = ...
QM.Data = QM.Data or {}

local D = { tokens = {}, env = nil, rates = nil }
QM.Data.Port = D

local NOTICE = { death = "PlayerDied", revive = "PlayerRevived", kill = "MobKilled", zone = "ZoneEntered" }

local function port() return QM.Bus.Port("Data") end

-- Adds world = { wx, wy, instance } to a place with a map and map coordinates.
function D.Stamp(spot)
    local fn = D.env and D.env.world
    if type(spot) ~= "table" or spot.world or type(fn) ~= "function" then return spot end
    if not (spot.uiMapId and spot.x and spot.y) then return spot end
    local ok, wx, wy, inst = pcall(fn, spot.uiMapId, spot.x, spot.y)
    if ok and type(wx) == "number" and type(wy) == "number" then
        spot.world = { wx = wx, wy = wy, instance = inst }
    end
    return spot
end

function D.StampFacts(f)
    D.Stamp(f.giver)
    D.Stamp(f.turnIn)
    for _, o in ipairs(f.objectives or {}) do
        for _, loc in ipairs(o.locations or {}) do D.Stamp(loc) end
        -- Yards between neighbouring spawns: the map-fraction spacing times this map's yards per
        -- fraction, from two reference points converted to world positions.
        if o.spawnSpacing and o.spawnRef and o.spawnSpacingMap and not o.spawnSpacingYards then
            local a = D.Stamp({ uiMapId = o.spawnSpacingMap, x = o.spawnRef[1][1], y = o.spawnRef[1][2] })
            local b = D.Stamp({ uiMapId = o.spawnSpacingMap, x = o.spawnRef[2][1], y = o.spawnRef[2][2] })
            if a.world and b.world and a.world.instance == b.world.instance then
                local wd = math.sqrt((a.world.wx - b.world.wx) ^ 2 + (a.world.wy - b.world.wy) ^ 2)
                local md = math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
                if md > 0 and wd > 0 then o.spawnSpacingYards = o.spawnSpacing * wd / md end
            end
        end
    end
    return f
end

function D.Stop()
    for _, token in ipairs(D.tokens) do QM.Bus.Unsubscribe(token) end
    D.tokens = {}
end

function D.Start(env)
    D.Stop()
    env = env or {}
    D.env = env
    env.store = QM.Data.History.Attach(env.store)
    D.rates = QM.Data.Rates.FromEvents(env.store.events, env.store.archivedCells, env.store.compactCarry)
    local p = port()
    local function on(name, fn) D.tokens[#D.tokens + 1] = p.Subscribe(name, fn) end

    on("QuestFactsRead", function(q)
        local Own = QM.Data.Own
        local hasOwn = Own and Own.HasData()
        if not hasOwn then
            p.Publish("QuestFactsLoaded", QM.Entities.Fail("source-loading", { requestId = q and q.requestId }))
            return
        end
        local facts, missing = {}, {}
        local log, logTypes
        for _, id in ipairs(q and q.questIds or {}) do
            local f = Own.Facts(id)
            if f then
                -- Objective counts and types come from the quest log when the quest is in it.
                if log == nil then log, logTypes = D.LogObjectives() end
                local need = log[id]
                local types = logTypes and logTypes[id]
                local guessed = false
                if not need then need, guessed = D.QuestCounts(id, f) end
                if not types then types = D.QuestTypes(id) end
                if need or types then
                    for i, o in ipairs(f.objectives or {}) do
                        -- Match by the objective's own number: some quests skip numbers (1 and 3).
                        local k = tonumber(o.n) or i
                        if need and need[k] and (not o.count or (o.countGuessed and not guessed)) then
                            o.count = need[k]
                            o.countGuessed = guessed or nil
                        end
                        local lt = types and types[k]
                        if type(lt) == "string" and lt ~= "" and lt ~= "other" then
                            o.type = lt
                            if (lt == "monster" or lt == "killcredit") and not o.mobLevelMin and f.level then
                                o.mobLevelMin = f.level
                                o.mobLevelMax = f.level
                                o.targetIds = o.targetIds or { "q" .. tostring(id) .. ":" .. tostring(k) }
                            end
                        end
                    end
                end
                facts[#facts + 1] = D.StampFacts(f)
            else
                missing[#missing + 1] = id
            end
        end
        p.Publish("QuestFactsLoaded", { facts = facts, missing = #missing > 0 and missing or nil,
                                        requestId = q and q.requestId })
    end)

    on("PlayerStateRead", function(q)
        local key = env.charKey and env.charKey()
        local state = QM.Data.Player.Read(env.playerApi, QM.Data.History.Abandoned(env.store, key))
        state.requestId = q and q.requestId
        D.Stamp(state.position)
        if env.crossings then
            local okC, list = pcall(env.crossings)
            state.crossings = okC and type(list) == "table" and list or nil
        end
        p.Publish("PlayerStateLoaded", state)
    end)

    -- The quests in reach: the quests the tracker offers today with routing's minutes to each.
    on("AuditSave", function(a)
        if type(a) == "table" and type(a.chars) == "table" and type(env.store) == "table" then
            env.store.audit = { chars = a.chars }
        end
    end)
    on("AuditRead", function(q)
        local a = type(env.store) == "table" and env.store.audit or nil
        p.Publish("AuditLoaded", { chars = type(a) == "table" and type(a.chars) == "table" and a.chars or {},
                                   requestId = q and q.requestId })
    end)

    on("QuestCandidatesRead", function(q)
        local fn = env.candidates
        if type(fn) ~= "function" then
            p.Publish("QuestCandidatesLoaded", QM.Entities.Fail("source-loading", { requestId = q and q.requestId }))
            return
        end
        local ok, list, uiMapId = pcall(fn, q and q.max)
        if not ok or type(list) ~= "table" then
            p.Publish("QuestCandidatesLoaded", QM.Entities.Fail("source-loading", { requestId = q and q.requestId }))
            return
        end
        local out = {}
        for _, c in ipairs(list) do
            local id = type(c) == "table" and tonumber(c.questId)
            if id and id > 0 and id % 1 == 0 then
                out[#out + 1] = { questId = id, minutes = tonumber(c.minutes), how = type(c.how) == "string" and c.how or nil,
                                  inLog = c.inLog == true or nil, score = tonumber(c.score), rank = tonumber(c.rank),
                                  uiMapId = tonumber(c.uiMapId), zone = type(c.zone) == "string" and c.zone or nil,
                                  current = c.current == true or nil }
            end
        end
        -- The player's zone map: the source's second value, else the map of a current-zone row.
        local here = tonumber(type(uiMapId) == "table" and uiMapId.uiMapId or uiMapId)
        if not here then
            for _, c in ipairs(out) do if c.current and c.uiMapId then here = c.uiMapId break end end
        end
        p.Publish("QuestCandidatesLoaded", { candidates = out, uiMapId = here, requestId = q and q.requestId })
    end)

    on("RatesRead", function(q)
        local R = QM.Data.Rates
        if type(R.FlushFarm) == "function" then R.FlushFarm(D.rates) end
        local cells = D.rates.cells
        local out = {}
        if q and type(q.keys) == "table" then
            for _, key in ipairs(q.keys) do
                if cells[key] then out[#out + 1] = cells[key] end
            end
        else
            out = R.List(cells)
        end
        local estimates
        if q and type(q.models) == "table" then
            estimates = {}
            for key, model in pairs(q.models) do estimates[#estimates + 1] = R.Estimate(cells, key, model) end
            table.sort(estimates, function(a, b) return a.key < b.key end)
        end
        p.Publish("RatesLoaded", { cells = out, estimates = estimates, requestId = q and q.requestId })
    end)

    -- A travel leg from routing: its answered minutes and the minutes it really took.
    on("TravelLegSave", function(leg)
        if type(leg) ~= "table" then return end
        local ev = { type = "leg", legFrom = leg.from, legTo = leg.to, legMin = leg.modelMinutes,
                     legActual = leg.actualMinutes, uiMapId = leg.uiMapId }
        if env.stamp then env.stamp(ev) end
        if type(ev.t) == "number" then D.Record(ev) end
    end)

    -- Plan pick and trip breakdown: logged automatically when the top pick or its numbers change.
    local lastPlanSig
    on("PlanTelemetrySave", function(pt)
        if type(pt) ~= "table" then return end
        local ids = {}
        for i, id in ipairs(type(pt.pick) == "table" and pt.pick or {}) do ids[i] = tostring(id) end
        local sig = table.concat(ids, ",") .. "|" .. tostring(math.floor((pt.xp or 0) + 0.5))
                    .. "|" .. tostring(math.floor((pt.minutes or 0) * 10 + 0.5))
                    .. "|" .. tostring(math.floor((pt.baseline or 0) + 0.5))
        if sig == lastPlanSig then return end
        lastPlanSig = sig
        local ev = {
            type = "plan",
            pick = pt.pick,
            xp = pt.xp,
            mobXp = pt.mobXp,
            minutes = pt.minutes,
            travelMin = pt.travelMin,
            objMin = pt.objMin,
            stopsMin = pt.stopsMin,
            riskMin = pt.riskMin,
            baseline = pt.baseline,
        }
        if env.stamp then env.stamp(ev) end
        if type(ev.t) == "number" then D.Record(ev) end
    end)

    on("GuidePicksRead", function(q)
        local F = QM.Data.GuideFavor
        -- A populated public table is reported as "public-rows" so the optimizer treats it as
        -- active even when none of the requested quests has a row.
        local source = F.source
        if source == "public" and #F.rows > 0 then source = "public-rows" end
        p.Publish("GuidePicksLoaded", { rows = F.Select(q and q.questIds, q and q.level), source = source,
                                        requestId = q and q.requestId })
    end)
    return env
end

-- questId -> { need per objective }, questId -> { type per objective } from the player's quest log.
function D.LogObjectives()
    local counts, types = {}, {}
    local api = D.env and D.env.playerApi
    local ok, rows = pcall(api and api.questLog or function() return {} end)
    for _, r in ipairs(ok and type(rows) == "table" and rows or {}) do
        local id = type(r) == "table" and tonumber(r.questID)
        if id and type(r.objectives) == "table" then
            local need, tmap = {}, {}
            for i, o in ipairs(r.objectives) do
                local k = tonumber(o["in" .. "dex"]) or i
                need[k] = tonumber(o.need)
                if type(o.type) == "string" and o.type ~= "" then tmap[k] = o.type end
            end
            counts[id] = need
            types[id] = tmap
        end
    end
    return counts, types
end

-- questId -> { need per objective } from the player's quest log.
function D.LogCounts()
    local counts = D.LogObjectives()
    return counts
end

-- Objective types of a quest that is not in the log, when the game edge can read them.
function D.QuestTypes(id)
    local api = D.env and D.env.playerApi
    if api and type(api.objectiveTypes) == "function" then
        local ok, types = pcall(api.objectiveTypes, id)
        if ok and type(types) == "table" then return types end
    end
    return nil
end

-- Objective counts of a quest that is not in the log (a pickup in reach): from the client's
-- objective list for that quest when the game edge can read it, else from the quest data's
-- objective text when it names exactly one number per objective ("Kill 10 ... and 5 ...").
function D.QuestCounts(id, facts)
    local api = D.env and D.env.playerApi
    if api and type(api.objectiveNeeds) == "function" then
        local ok, need = pcall(api.objectiveNeeds, id)
        if ok and type(need) == "table" and #need > 0 then return need, false end
    end
    local objs = facts and facts.objectives
    if type(objs) ~= "table" or #objs == 0 then return nil end
    local text = facts and facts.objectiveLines
    if type(text) == "table" then text = table.concat(text, " ") end
    if type(text) ~= "string" or text == "" then return nil end
    -- Numbers in brackets are not counts ("Lesser Heal (Rank 2)").
    text = text:gsub("%b()", " ")
    local nums = {}
    for n in text:gmatch("%d+") do nums[#nums + 1] = tonumber(n) end
    if #nums ~= #objs then return nil end
    -- Key the guessed counts by objective number, in list order.
    local byN = {}
    for i, o in ipairs(objs) do byN[tonumber(o.n) or i] = nums[i] end
    return byN, true
end

-- One play log entry: stored, folded into the rates, and announced.
function D.Record(ev)
    local env = D.env
    if not env or not QM.Data.History.Record(env.store, ev, QM.Data.Rates) then return false end
    if D.rates then QM.Data.Rates.Feed(D.rates, ev) end
    local p = port()
    p.Publish("TelemetryRecorded", ev)
    local notice = NOTICE[ev.type]
    if notice then p.Publish(notice, ev) end
    return true
end

function D.Xp(gain)
    port().Publish("XpGained", gain)
end

-- A new flight point (the game edge saw one more known node on the taxi map). info =
-- { faction = "A" or "H", knownTaxi = set of node names }.
function D.TaxiLearned(info)
    local env = D.env or {}
    local api = type(env.playerApi) == "table" and env.playerApi or {}
    local key = type(env.charKey) == "function" and env.charKey() or nil
    local level = type(api.level) == "function" and tonumber(api.level()) or nil
    port().Publish("TaxiLearned", { key = tostring(key or "unknown"), faction = info and info.faction or "A",
                                    level = level or 1, knownTaxi = info and info.knownTaxi or {} })
end

-- Loads guide favor rows (the public table, or a private one) and announces the change.
function D.LoadFavor(t, source)
    local kept, refused = QM.Data.GuideFavor.Load(t, source)
    port().Publish("SourceChanged", { source = "guideFavor", rows = kept, refused = refused, from = source })
    return kept, refused
end
