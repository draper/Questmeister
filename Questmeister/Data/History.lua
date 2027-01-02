-- Data/History.lua: the play log the optimizer learns from. Pure Lua 5.1, no game calls.
-- Holds per-objective progress detection and the time split for quest timing, plus the session
-- event list (accepts, turn-ins, kills, deaths, revives, zones, levels, thinned positions) and the
-- abandoned quests per character. Data/Game.lua passes the SavedVariables table in.
local _, QM = ...
QM.Data = QM.Data or {}

local H = {
    EVENT_CAP = 5000,       -- recent session events kept; older chunks compact into archivedCells
    COMPACT_BATCH = 500,    -- events folded into archivedCells per compaction pass
    ABANDON_CAP = 500,      -- abandoned quest ids kept per character
    POS_SECS = 5,           -- seconds between kept positions
    POS_MOVE = 0.002,       -- map fraction a position must move to be kept
    PROGRESS_SHARE = 0.75,  -- part of a tick for quests that progressed (starting value)
    VERSION = 2,
    TYPES = {
        accept = 1, progress = 1, complete = 1, turnin = 1, abandon = 1, kill = 1, death = 1, revive = 1,
        zone = 1, level = 1, bag = 1, vendor = 1, rested = 1, pos = 1, leg = 1, stall = 1,
        login = 1, logout = 1, plan = 1, xp = 1, loot = 1,
    },
}
QM.Data.History = H

-- A save compacted before farming sessions were tracked no longer has the events needed to
-- rebuild farming totals for the archived part. That part stays no-data. Events already stored
-- when the save is first seen are not rebuilt either. Events recorded after that are tracked.
-- farmSkip counts how many of the current events are still those earlier events.
local function markLegacyFarming(store, rates)
    local cc = store.compactCarry
    if type(cc) == "table" and cc.farmSkip ~= nil then return cc.farmLegacy == true end
    local already = type(cc) == "table" and cc.farmLegacy == true
    local compacted = (tonumber(store.archivedCount) or 0) > 0
    if cc ~= nil then compacted = true end
    if type(store.archivedCells) == "table" and next(store.archivedCells) ~= nil then compacted = true end
    if not already and not compacted then return false end
    if not already and type(cc) == "table" and type(cc.farmOpen) == "table" then return false end
    if type(cc) ~= "table" then
        cc = {}
        store.compactCarry = cc
    end
    cc.farmLegacy = true
    cc.farmSkip = type(store.events) == "table" and #store.events or 0
    if type(cc.farmOpen) ~= "table" then cc.farmOpen = {} end
    if not already and type(store.archivedCells) == "table" then
        rates = rates or (QM.Data and QM.Data.Rates)
        local prefix = type(rates) == "table" and rates.FARM_PREFIX or "farmactive:"
        for k in pairs(store.archivedCells) do
            if type(k) == "string" and k:sub(1, #prefix) == prefix then store.archivedCells[k] = nil end
        end
    end
    return true
end

-- Makes sure the store has its lists. Migration from v1 to v2 sets version = 2 and initializes
-- archivedCells, archivedCount, openQuests, and playClock while keeping existing v1 events as
-- they are (not rewritten); all v2 readers accept old events without the new fields.
function H.Attach(store)
    store = type(store) == "table" and store or {}
    if type(store.events) ~= "table" then store.events = {} end
    if type(store.abandoned) ~= "table" then store.abandoned = {} end
    if type(store.completed) ~= "table" then store.completed = {} end
    if type(store.archivedCells) ~= "table" then store.archivedCells = {} end
    if type(store.archivedCount) ~= "number" then store.archivedCount = 0 end
    if type(store.openQuests) ~= "table" then store.openQuests = {} end
    if type(store.playClock) ~= "table" then store.playClock = {} end
    markLegacyFarming(store)
    local rates = QM.Data and QM.Data.Rates
    if rates and type(rates.CopyCells) == "function" and type(rates.TrimFarmWindow) == "function"
       and type(store.archivedCells) == "table" then
        for k, c in pairs(store.archivedCells) do
            if type(k) == "string" and k:sub(1, #rates.FARM_PREFIX) == rates.FARM_PREFIX and type(c) == "table"
               and type(c.cal) == "table" and type(c.cal.entries) == "table"
               and #c.cal.entries > rates.FARM_MAX_SESSIONS then
                local copied = rates.CopyCells({ [k] = c })[k]
                if copied then store.archivedCells[k] = copied end
            end
        end
    end
    store.version = H.VERSION
    return store
end

-- Per-objective progress. best holds the highest count seen for each objective; counts is this
-- read (numbers, or nil when the client gave nothing). Only a known count above a known best is
-- progress: a missing read, a drop, or a first read never counts, so a flapping API cannot hand
-- a quest the whole tick. Returns true when something rose.
function H.Progress(best, counts)
    if type(best) ~= "table" or type(counts) ~= "table" then return false end
    local rose = false
    for k, v in pairs(counts) do
        if k ~= "n" and type(v) == "number" then
            local b = best[k]
            if b == nil then
                best[k] = v
            elseif v > b then
                best[k] = v
                rose = true
            end
        end
    end
    return rose
end

-- Splits dt seconds across the active quests: { { id = questId, rose = bool }, ... }.
-- With progress: the quests that rose share PROGRESS_SHARE, the rest share what is left.
-- Without: every active quest gets an equal part, complete ones too. Every quest gets time.
function H.Split(dt, quests)
    local out = {}
    if type(dt) ~= "number" or dt <= 0 or type(quests) ~= "table" or #quests == 0 then return out end
    local rose, rest = {}, {}
    for _, q in ipairs(quests) do
        if q.rose then rose[#rose + 1] = q.id else rest[#rest + 1] = q.id end
    end
    if #rose == 0 or #rest == 0 then
        local each = dt / #quests
        for _, q in ipairs(quests) do out[q.id] = (out[q.id] or 0) + each end
        return out
    end
    local hot = dt * H.PROGRESS_SHARE / #rose
    local cold = dt * (1 - H.PROGRESS_SHARE) / #rest
    for _, id in ipairs(rose) do out[id] = (out[id] or 0) + hot end
    for _, id in ipairs(rest) do out[id] = (out[id] or 0) + cold end
    return out
end

-- Compacts the oldest batch of events into store.archivedCells and store.compactCarry before
-- removing them from store.events. Rate cells and boundary carry survive compaction; raw
-- positions, quest ids, and timestamps of folded events are intentionally dropped to keep
-- SavedVariables bounded. Trims only after a successful fold.
function H.Compact(store, drop, rates)
    if type(store) ~= "table" or type(store.events) ~= "table" then return 0 end
    local list = store.events
    drop = tonumber(drop) or math.max(1, math.floor(H.EVENT_CAP / 10))
    if drop > #list then drop = #list end
    if drop <= 0 then return 0 end
    rates = rates or (QM.Data and QM.Data.Rates)
    if type(rates) ~= "table" or type(rates.NewState) ~= "function" or type(rates.Feed) ~= "function" then
        return 0
    end
    markLegacyFarming(store, rates)
    local archived = type(store.archivedCells) == "table" and store.archivedCells or {}
    local okFold, state = pcall(function()
        local st = rates.NewState(archived)
        if type(store.compactCarry) == "table" then
            local cc = store.compactCarry
            if type(cc.lastT) == "table" then
                for k, v in pairs(cc.lastT) do if type(v) == "number" then st.lastT[k] = v end end
            end
            if type(cc.lastKill) == "table" then
                for k, v in pairs(cc.lastKill) do if type(v) == "number" then st.lastKill[k] = v end end
            end
            if type(cc.lastKillMap) == "table" then for k, v in pairs(cc.lastKillMap) do st.lastKillMap[k] = v end end
            if type(cc.where) == "table" then
                for k, v in pairs(cc.where) do
                    if type(v) == "table" then
                        st.where[k] = { uiMapId = tonumber(v.uiMapId), level = tonumber(v.level) }
                    end
                end
            end
            if type(cc.dead) == "table" then for k, v in pairs(cc.dead) do st.dead[k] = v end end
            if type(cc.farmOpen) == "table" and type(rates.CleanFarmOpen) == "function" then st.farmOpen = rates.CleanFarmOpen(cc.farmOpen) end
            local skip = tonumber(cc.farmSkip)
            if skip and skip > 0 then st.farmSkip = skip end
        end
        for i = 1, drop do
            rates.Feed(st, list[i])
        end
        if type(rates.FlushFarm) == "function" then rates.FlushFarm(st) end
        if type(rates.CapCell) == "function" then
            for _, c in pairs(st.cells) do rates.CapCell(c) end
        end
        return st
    end)
    if not okFold or type(state) ~= "table" then return 0 end
    store.archivedCells = state.cells
    store.compactCarry = {
        lastT = state.lastT,
        lastKill = state.lastKill,
        lastKillMap = state.lastKillMap,
        where = state.where,
        dead = state.dead,
        farmOpen = state.farmOpen,
        farmLegacy = type(store.compactCarry) == "table" and store.compactCarry.farmLegacy == true or nil,
        farmSkip = (function()
            local skip = type(store.compactCarry) == "table" and tonumber(store.compactCarry.farmSkip) or nil
            if not skip then return nil end
            skip = skip - drop
            if skip < 0 then skip = 0 end
            return skip
        end)(),
    }
    local kept = {}
    for i = drop + 1, #list do kept[#kept + 1] = list[i] end
    store.events = kept
    store.archivedCount = (tonumber(store.archivedCount) or 0) + drop
    return drop
end

-- Appends one SessionEvent. Compacts the oldest batch into archivedCells when the rolling window fills.
function H.Record(store, ev, rates)
    if type(store) ~= "table" or type(ev) ~= "table" or not H.TYPES[ev.type] then return false end
    local list = store.events
    list[#list + 1] = ev
    if #list > H.EVENT_CAP then
        local drop = math.max(1, math.floor(H.EVENT_CAP / 10))
        H.Compact(store, drop, rates)
    end
    return true
end

-- Whether a position sample is worth keeping after the last kept one.
function H.KeepPosition(last, ev)
    if type(ev) ~= "table" or type(ev.x) ~= "number" or type(ev.y) ~= "number" then return false end
    if type(last) ~= "table" then return true end
    if (ev.t or 0) - (last.t or 0) < H.POS_SECS then return false end
    if ev.uiMapId ~= last.uiMapId then return true end
    local dx, dy = ev.x - (last.x or 0), ev.y - (last.y or 0)
    return dx * dx + dy * dy >= H.POS_MOVE * H.POS_MOVE
end

function H.Abandon(store, char, questId)
    if type(store) ~= "table" or not char or type(questId) ~= "number" then return end
    local list = store.abandoned[char]
    if type(list) ~= "table" then list = {} store.abandoned[char] = list end
    for i = #list, 1, -1 do
        if list[i] == questId then table.remove(list, i) end
    end
    list[#list + 1] = questId
    while #list > H.ABANDON_CAP do table.remove(list, 1) end
end

-- Accepting a quest again takes it off the abandoned list.
function H.Unabandon(store, char, questId)
    local list = type(store) == "table" and store.abandoned and store.abandoned[char]
    if type(list) ~= "table" then return end
    for i = #list, 1, -1 do
        if list[i] == questId then table.remove(list, i) end
    end
end

-- The completed-quest list at the last login, one copy per character (sorted ids).
function H.SetCompleted(store, char, set)
    if type(store) ~= "table" or not char or type(set) ~= "table" then return 0 end
    local list = {}
    for k, v in pairs(set) do
        local id = (v == true and type(k) == "number" and k) or (type(v) == "number" and v) or nil
        if id then list[#list + 1] = id end
    end
    table.sort(list)
    store.completed[char] = list
    return #list
end

function H.Abandoned(store, char)
    local list = type(store) == "table" and store.abandoned and store.abandoned[char]
    local out = {}
    for _, id in ipairs(type(list) == "table" and list or {}) do out[#out + 1] = id end
    return out
end
