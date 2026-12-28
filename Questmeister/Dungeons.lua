-- Questmeister dungeons: the DUNGEONS group under ATTUNEMENTS and the level-up range notice.
-- Pure Lua 5.1 state and text; it builds no frames and registers no events. DungeonPanel.lua draws the
-- group in Three Lanes and the notice above the Lodestar, and forwards the game events to handleEvent.
-- Data lives in DungeonData.lua; tools/test_dungeons.lua checks it against the compiled quest tables.
local _, QM = ...

local DG = {}
QM.Dungeons = DG

DG.KEY = "quest:dungeons"
DG.LANE_KEYS = { pick = "pick:dungeons", quest = "quest:dungeons", turn = "turn:dungeons" }
DG.DOT = " \194\183 "
DG.DASH = "\226\128\147"
DG.COLORS = { violet = "A58BFF", muted = "7590AC", secondary = "A9C0D6", done = "47D18C", blue = "56B4FF" }
DG.LANE_COLORS = { pick = "56B4FF", quest = "A58BFF", turn = "47D18C" }

function DG.laneKey(lane)
    return DG.LANE_KEYS[lane] or DG.KEY
end
DG.GIVER_FALLBACK = "Quest giver"
DG.EYEBROW = "DUNGEON UNLOCKED"
DG.GAP = 8            -- px between the notice and the tracker, and between stacked notices
DG.NOTICE_H = 124     -- notice height in px
DG.TOP_MARGIN = 0.2   -- a notice never sits in the top fifth of the screen

-- Runtime state that lives only for this session.
DG.pending = {}
DG.active = {}
DG.lastLevel = nil
DG.onNotice = nil

local function data()
    local d = QM.DungeonData
    return type(d) == "table" and d or { list = {}, npcs = {}, maps = {} }
end

local function safe(fn, ...)
    if type(fn) ~= "function" then
        return nil
    end
    local ok, a, b, c = pcall(fn, ...)
    if ok then
        return a, b, c
    end
    return nil
end

function DG.list()
    return data().list or {}
end

function DG.find(key)
    for _, d in ipairs(DG.list()) do
        if d.key == key then
            return d
        end
    end
    return nil
end

function DG.faction()
    local v = UnitFactionGroup and safe(UnitFactionGroup, "player")
    if v == "Alliance" then
        return "A"
    elseif v == "Horde" then
        return "H"
    end
    return nil
end

function DG.playerLevel()
    local v = UnitLevel and safe(UnitLevel, "player")
    return type(v) == "number" and v or nil
end

function DG.inCombat(opts)
    if type(opts) == "table" and opts.inCombat ~= nil then
        return opts.inCombat == true
    end
    if InCombatLockdown then
        return safe(InCombatLockdown) == true
    end
    return false
end

-- Saved variables ----------------------------------------------------------------------------

local function settings()
    if type(QUESTMEISTER_DB) ~= "table" then
        QUESTMEISTER_DB = {}
    end
    if type(QUESTMEISTER_DB.settings) ~= "table" then
        QUESTMEISTER_DB.settings = {}
    end
    return QUESTMEISTER_DB.settings
end

local function store()
    settings()
    if type(QUESTMEISTER_DB.dungeons) ~= "table" then
        QUESTMEISTER_DB.dungeons = {}
    end
    local s = QUESTMEISTER_DB.dungeons
    if type(s.noticed) ~= "table" then
        s.noticed = {}
    end
    return s
end

function DG.closed(lane)
    local db = QUESTMEISTER_DB
    if type(db) ~= "table" or type(db.settings) ~= "table" then
        return false
    end
    if lane == "pick" or lane == "turn" then
        local byLane = db.settings.dungeonsClosedByLane
        return type(byLane) == "table" and byLane[lane] == true
    end
    return db.settings.dungeonsClosed == true
end

function DG.setClosed(v, lane)
    local val = v and true or false
    local s = settings()
    if lane == "pick" or lane == "turn" then
        if type(s.dungeonsClosedByLane) ~= "table" then
            s.dungeonsClosedByLane = {}
        end
        s.dungeonsClosedByLane[lane] = val
    elseif lane == "quest" then
        s.dungeonsClosed = val
    else
        s.dungeonsClosed = val
        if type(s.dungeonsClosedByLane) == "table" then
            s.dungeonsClosedByLane.pick = val
            s.dungeonsClosedByLane.turn = val
        end
    end
end

-- Dungeons start collapsed (a sub-header and its one-line summary); a saved false means the player expanded it.
function DG.isCollapsed(key, lane)
    local db = QUESTMEISTER_DB
    local t = type(db) == "table" and type(db.settings) == "table" and db.settings.dungeonsCollapsed
    if type(t) ~= "table" then
        return true
    end
    if lane == "pick" or lane == "turn" then
        local lk = lane .. ":" .. key
        if t[lk] ~= nil then
            return t[lk] ~= false
        end
    end
    return t[key] ~= false
end

function DG.setCollapsed(key, v, lane)
    local val = v and true or false
    local s = settings()
    if type(s.dungeonsCollapsed) ~= "table" then
        s.dungeonsCollapsed = {}
    end
    if lane == "pick" or lane == "turn" then
        s.dungeonsCollapsed[lane .. ":" .. key] = val
    elseif lane == "quest" then
        s.dungeonsCollapsed[key] = val
    else
        s.dungeonsCollapsed[key] = val
        s.dungeonsCollapsed["pick:" .. key] = nil
        s.dungeonsCollapsed["turn:" .. key] = nil
    end
end

-- One entry per character; the key is name-realm.
function DG.charKey()
    local name = UnitName and safe(UnitName, "player")
    local realm = GetRealmName and safe(GetRealmName)
    if type(name) ~= "string" or name == "" then
        name = "player"
    end
    if type(realm) ~= "string" or realm == "" then
        realm = "realm"
    end
    return name .. "-" .. realm
end

function DG.noticed(key)
    local db = QUESTMEISTER_DB
    local s = type(db) == "table" and db.dungeons
    local mine = type(s) == "table" and type(s.noticed) == "table" and s.noticed[DG.charKey()]
    return type(mine) == "table" and mine[key] ~= nil
end

local function markNoticed(key, level)
    local s = store()
    local ck = DG.charKey()
    if type(s.noticed[ck]) ~= "table" then
        s.noticed[ck] = {}
    end
    s.noticed[ck][key] = level or true
end

-- Quest state ----------------------------------------------------------------------------------

-- opts.log / opts.completed / opts.readyToTurnIn may be sets (qid -> true), opts.logRows may be
-- live quest log rows, or opts.inLog / opts.done / opts.isReady may be functions.
local function stateFns(opts)
    opts = opts or {}
    local logById = nil
    if type(opts.logRows) == "table" then
        logById = {}
        for _, r in ipairs(opts.logRows) do
            if type(r) == "table" and r.questID then
                logById[r.questID] = r
            end
        end
    end
    local function apiInLog(q)
        local idx
        if C_QuestLog and C_QuestLog.GetLogIndexForQuestID then
            idx = safe(C_QuestLog.GetLogIndexForQuestID, q)
        elseif GetQuestLogIndexByID then
            idx = safe(GetQuestLogIndexByID, q)
        end
        return type(idx) == "number" and idx > 0
    end
    local function apiIsComplete(q)
        local v
        if C_QuestLog and C_QuestLog.IsComplete then
            v = safe(C_QuestLog.IsComplete, q)
        elseif IsQuestComplete then
            v = safe(IsQuestComplete, q)
        end
        return v == true
    end
    local inLog, done, isReady = opts.inLog, opts.done, opts.isReady
    if type(inLog) ~= "function" then
        local set = opts.log
        if type(set) == "table" then
            inLog = function(q) return set[q] == true end
        elseif logById then
            inLog = function(q) return logById[q] ~= nil or apiInLog(q) end
        else
            inLog = apiInLog
        end
    end
    if type(done) ~= "function" then
        local set = opts.completed
        if type(set) == "table" then
            done = function(q) return set[q] == true end
        else
            done = function(q)
                local v
                if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then
                    v = safe(C_QuestLog.IsQuestFlaggedCompleted, q)
                elseif IsQuestFlaggedCompleted then
                    v = safe(IsQuestFlaggedCompleted, q)
                end
                return v == true
            end
        end
    end
    if type(isReady) ~= "function" then
        local set = opts.readyToTurnIn or opts.complete
        if type(set) == "table" then
            isReady = function(q) return set[q] == true end
        elseif logById then
            local readyFn = QM.questReadyForTurnIn
            isReady = function(q)
                local r = logById[q]
                if r then
                    if type(readyFn) == "function" then
                        return readyFn(r) == true
                    end
                    return r.isComplete == true
                end
                return apiIsComplete(q)
            end
        else
            isReady = apiIsComplete
        end
    end
    return inLog, done, isReady
end

-- Class and race come from the player; when unknown, the row is not filtered out on that field.
function DG.playerClass()
    if not UnitClass then
        return nil
    end
    local _, token = safe(UnitClass, "player")
    return type(token) == "string" and token or nil
end

function DG.playerRace()
    if not UnitRace then
        return nil
    end
    local _, token = safe(UnitRace, "player")
    return type(token) == "string" and token or nil
end

local function forPlayer(row, fac, class, race)
    if row.f ~= "B" and fac ~= nil and row.f ~= fac then
        return false
    end
    if row.class and class and row.class ~= class then
        return false
    end
    if row.races and race then
        local Races = QM.Data and QM.Data.Races
        if Races and Races.matches then
            if not Races.matches(row.races, race, fac) then
                return false
            end
        else
            local hit = false
            for _, r in ipairs(row.races) do
                if r == race then
                    hit = true
                end
            end
            if not hit then
                return false
            end
        end
    end
    return true
end

local function prereqsMet(row, done)
    for _, p in ipairs(row.pre or {}) do
        if not done(p) then
            return false
        end
    end
    if row.any and #row.any > 0 then
        for _, p in ipairs(row.any) do
            if done(p) then
                return true
            end
        end
        return false
    end
    return true
end

-- Text ---------------------------------------------------------------------------------------

function DG.rangeText(d)
    return d.lo .. DG.DASH .. d.hi
end

function DG.inRange(d, level)
    return type(level) == "number" and level >= d.lo and level <= d.hi
end

function DG.giverName(row)
    return (data().npcs or {})[row.npc] or DG.GIVER_FALLBACK
end

function DG.travelCost(row, d)
    if row.inside or row.map == d.entranceMap then
        return 0
    end
    return 1
end

function DG.travelNote(row, d)
    if row.inside then
        return "Inside " .. d.name
    elseif row.map == d.entranceMap then
        return "Near the entrance"
    end
    return "Travel to " .. d.entrance
end

local function plural(n, one, many)
    return n .. " " .. (n == 1 and one or many)
end

local function hex(color, text)
    return "|cff" .. color .. text .. "|r"
end

-- "Name · range" and "X of Y picked up": the two halves of the sub-header. The 270 px lane shows them
-- on two deliberate lines; read together they are the spec text "Name · range · X of Y picked up".
function DG.headerTitle(g, colored, lane)
    local range = DG.rangeText(g.d)
    if colored then
        local col = DG.LANE_COLORS[lane or "quest"] or DG.COLORS.violet
        range = hex(col, range)
        return g.d.name .. hex(DG.COLORS.muted, DG.DOT) .. range
    end
    return g.d.name .. DG.DOT .. range
end

function DG.countText(g, colored)
    local count = g.picked .. " of " .. g.total .. " picked up"
    if colored then
        count = hex(DG.COLORS.secondary, count)
    end
    return count
end

-- "Name · range · X of Y picked up"; colored = true wraps the range in violet and dots in muted.
function DG.headerText(g, colored)
    local dot = colored and hex(DG.COLORS.muted, DG.DOT) or DG.DOT
    return DG.headerTitle(g, colored) .. dot .. DG.countText(g, colored)
end

function DG.progressText(g)
    return g.picked .. " / " .. g.total
end

function DG.pickProgressText(g)
    if (g.picked or 0) == 0 then
        return "0 / " .. g.total
    end
    return (g.unpicked or 0) .. " left"
end

function DG.turnProgressText(g)
    return (g.readyToTurnIn or 0) .. " ready"
end

function DG.turnCountText(g)
    return plural(g.readyToTurnIn or 0, "quest", "quests") .. " ready to turn in"
end

function DG.questCollapsedSummary(g)
    if (g.activeIncomplete or 0) == 0 then
        return nil
    end
    return plural(g.activeIncomplete, "quest", "quests") .. " in progress"
end

-- "Southshore & Ironforge · 4 quests ready" for a collapsed sub-header.
function DG.collapsedSummary(g)
    if g.ready == 0 then
        return nil
    end
    local seen, towns = {}, {}
    for _, r in ipairs(g.rows) do
        if r.status == "ready" and not seen[r.town] then
            seen[r.town] = true
            towns[#towns + 1] = r.town
        end
    end
    table.sort(towns)
    local list
    if #towns == 1 then
        list = towns[1]
    elseif #towns == 2 then
        list = towns[1] .. " & " .. towns[2]
    else
        list = table.concat(towns, ", ", 1, #towns - 1) .. " & " .. towns[#towns]
    end
    return list .. DG.DOT .. plural(g.ready, "quest", "quests") .. " ready"
end

function DG.badgeText(c)
    return (c and c.inRange or 0) .. " in range"
end

function DG.laneBadgeText(c, lane)
    if lane == "turn" then
        return plural(c and c.questCount or 0, "turn-in", "turn-ins")
    elseif lane == "quest" then
        return (c and c.inRange or 0) .. " active"
    end
    return DG.badgeText(c)
end

-- Collection ---------------------------------------------------------------------------------

-- status: picked (in the log or done), ready (can be picked up now), early (level too low), locked (prerequisite open).
local STATUS_ORDER = { ready = 1, early = 2, locked = 3, picked = 4 }

function DG.collectOne(d, level, fac, inLog, done, class, race, isReady)
    local g = {
        d = d, key = d.key, rows = {}, pickRows = {}, questRows = {}, turnRows = {},
        picked = 0, total = 0, ready = 0, unpicked = 0, activeIncomplete = 0, readyToTurnIn = 0, completed = 0,
    }
    for _, q in ipairs(d.quests or {}) do
        if forPlayer(q, fac, class, race) then
            local isDone = done(q.id) == true
            local isInLog = inLog(q.id) == true
            local isTurnIn = isInLog and (not isDone) and (type(isReady) == "function" and isReady(q.id) == true)
            local isActive = isInLog and (not isDone) and (not isTurnIn)
            local status, lane
            if isDone or isInLog then
                status = "picked"
                if isDone then
                    lane = nil
                elseif isTurnIn then
                    lane = "turn"
                else
                    lane = "quest"
                end
            elseif level and level < q.req then
                status = "early"
                lane = "pick"
            elseif not prereqsMet(q, done) then
                status = "locked"
                lane = "pick"
            else
                status = "ready"
                lane = "pick"
            end
            g.total = g.total + 1
            if status == "picked" then
                g.picked = g.picked + 1
                if isDone then
                    g.completed = g.completed + 1
                elseif isTurnIn then
                    g.readyToTurnIn = g.readyToTurnIn + 1
                elseif isActive then
                    g.activeIncomplete = g.activeIncomplete + 1
                end
            else
                g.unpicked = g.unpicked + 1
                if status == "ready" then
                    g.ready = g.ready + 1
                end
            end
            local row = {
                qid = q.id, name = q.name, level = q.lvl, req = q.req,
                chip = "L" .. q.lvl, giver = DG.giverName(q), town = q.town,
                travel = DG.travelNote(q, d), cost = DG.travelCost(q, d),
                status = status, picked = status == "picked", faction = q.f,
                lane = lane, readyToTurnIn = isTurnIn, activeIncomplete = isActive, completed = isDone,
            }
            g.rows[#g.rows + 1] = row
        end
    end
    table.sort(g.rows, function(a, b)
        if a.picked ~= b.picked then
            return b.picked
        end
        if not a.picked and a.cost ~= b.cost then
            return a.cost < b.cost
        end
        if a.level ~= b.level then
            return a.level < b.level
        end
        return a.qid < b.qid
    end)
    for _, row in ipairs(g.rows) do
        if row.lane == "pick" then
            g.pickRows[#g.pickRows + 1] = row
        elseif row.lane == "quest" then
            g.questRows[#g.questRows + 1] = row
        elseif row.lane == "turn" then
            g.turnRows[#g.turnRows + 1] = row
        end
    end
    g.collapsed = DG.isCollapsed(d.key)
    g.header = DG.headerText(g)
    return g
end

-- The DUNGEONS group for the player's level: only dungeons in range appear.
function DG.collect(opts)
    opts = opts or {}
    local level = opts.level or DG.playerLevel()
    local fac = opts.faction or DG.faction()
    local class, race = opts.class or DG.playerClass(), opts.race or DG.playerRace()
    local inLog, done, isReady = stateFns(opts)
    local groups = {}
    for _, d in ipairs(DG.list()) do
        if DG.inRange(d, level) then
            local g = DG.collectOne(d, level, fac, inLog, done, class, race, isReady)
            if g.total > 0 then
                groups[#groups + 1] = g
            end
        end
    end
    if #groups == 0 then
        return nil
    end
    table.sort(groups, function(a, b)
        if a.d.lo ~= b.d.lo then
            return a.d.lo < b.d.lo
        end
        return a.d.name < b.d.name
    end)
    return { groups = groups, inRange = #groups, closed = DG.closed(), level = level }
end

-- Lane-scoped DUNGEONS group:
--   "pick"  -> in-range dungeons with unpicked > 0 (unpicked quests only)
--   "quest" -> dungeons with activeIncomplete > 0 (in-log incomplete quests only)
--   "turn"  -> dungeons with readyToTurnIn > 0 (ready-to-turn-in quests only)
-- Returns nil when a lane has 0 matching dungeon quests.
function DG.collectForLane(lane, opts)
    opts = opts or {}
    local level = opts.level or DG.playerLevel()
    local fac = opts.faction or DG.faction()
    local class, race = opts.class or DG.playerClass(), opts.race or DG.playerRace()
    local inLog, done, isReady = stateFns(opts)
    local groups, qids, questCount = {}, {}, 0
    for _, d in ipairs(DG.list()) do
        local eligible = (lane ~= "pick") or DG.inRange(d, level)
        if eligible then
            local g = DG.collectOne(d, level, fac, inLog, done, class, race, isReady)
            local laneRows = (lane == "pick" and g.pickRows) or (lane == "quest" and g.questRows) or (lane == "turn" and g.turnRows) or {}
            if #laneRows > 0 then
                g.collapsed = DG.isCollapsed(d.key, lane)
                groups[#groups + 1] = g
                questCount = questCount + #laneRows
                for _, row in ipairs(laneRows) do
                    qids[row.qid] = true
                end
            end
        end
    end
    if #groups == 0 then
        return nil
    end
    table.sort(groups, function(a, b)
        if a.d.lo ~= b.d.lo then
            return a.d.lo < b.d.lo
        end
        return a.d.name < b.d.name
    end)
    return {
        lane = lane, groups = groups, inRange = #groups, questCount = questCount,
        qids = qids, closed = DG.closed(lane), level = level,
    }
end

function DG.collectLanes(opts)
    return {
        pick = DG.collectForLane("pick", opts),
        quest = DG.collectForLane("quest", opts),
        turn = DG.collectForLane("turn", opts),
    }
end

-- Level-up notice ---------------------------------------------------------------------------------

function DG.noticeText(name, n)
    return name .. " is in range" .. DG.DOT .. plural(n, "quest", "quests") .. " to pick up"
end

function DG.eyebrowText(level)
    return "LEVEL " .. tostring(level) .. DG.DOT .. DG.EYEBROW
end

local function readyCount(d, level, opts)
    local inLog, done = stateFns(opts)
    local o = opts or {}
    local g = DG.collectOne(d, level, o.faction or DG.faction(), inLog, done, o.class or DG.playerClass(), o.race or DG.playerRace())
    return g.ready
end

local function isPending(key)
    for _, p in ipairs(DG.pending) do
        if p.key == key then
            return true
        end
    end
    return false
end

-- PLAYER_LEVEL_UP: queue a notice for every dungeon that newly enters range with something to pick up.
function DG.onLevelUp(newLevel, opts)
    newLevel = tonumber(newLevel)
    if not newLevel then
        return {}
    end
    opts = opts or {}
    local prev = opts.prevLevel or DG.lastLevel or (newLevel - 1)
    DG.lastLevel = newLevel
    for _, d in ipairs(DG.list()) do
        local entered = prev < d.lo and newLevel >= d.lo and newLevel <= d.hi
        if entered and not DG.noticed(d.key) and not isPending(d.key) then
            if readyCount(d, newLevel, opts) > 0 then
                DG.pending[#DG.pending + 1] = { key = d.key, level = newLevel }
            end
        end
    end
    return DG.flush(opts)
end

-- Shows queued notices when the player is out of combat; in combat they wait.
function DG.flush(opts)
    local shown = {}
    if #DG.pending == 0 or DG.inCombat(opts) then
        return shown
    end
    local waiting = DG.pending
    DG.pending = {}
    local level = (opts and opts.level) or DG.playerLevel() or DG.lastLevel
    for _, p in ipairs(waiting) do
        local d = DG.find(p.key)
        local lvl = level or p.level
        if d and not DG.noticed(d.key) and DG.inRange(d, lvl) then
            local n = readyCount(d, lvl, opts)
            if n > 0 then
                markNoticed(d.key, p.level)
                local notice = {
                    key = d.key, name = d.name, count = n, level = p.level,
                    eyebrow = DG.eyebrowText(p.level), text = DG.noticeText(d.name, n),
                    buttons = { "Show", "Later" },
                }
                DG.active[#DG.active + 1] = notice
                shown[#shown + 1] = notice
                if type(DG.onNotice) == "function" then
                    safe(DG.onNotice, notice)
                end
            end
        end
    end
    return shown
end

local function removeActive(key)
    for i, n in ipairs(DG.active) do
        if n.key == key then
            table.remove(DG.active, i)
            return true
        end
    end
    return false
end

-- "Show": opens the group and that dungeon's sub-header, and closes the notice.
function DG.show(key)
    if not DG.find(key) then
        return nil
    end
    removeActive(key)
    DG.setClosed(false)
    DG.setCollapsed(key, false)
    return { group = DG.KEY, dungeon = key }
end

-- "Later": closes the notice. The dungeon was recorded when the notice appeared, so it does not return for this character.
function DG.later(key)
    return removeActive(key)
end

-- Header keys: per-lane group key (pick:dungeons / quest:dungeons / turn:dungeons), and <laneKey>:<dungeonKey>.
function DG.headerKey(key, lane)
    return DG.laneKey(lane) .. ":" .. key
end

-- A header click: open is the new state. Saved with the other settings.
function DG.onHeaderToggle(headerKey, open)
    if type(headerKey) ~= "string" then
        return false
    end
    for _, lane in ipairs({ "pick", "quest", "turn" }) do
        local base = DG.LANE_KEYS[lane]
        if headerKey == base then
            DG.setClosed(not open, lane)
            return true
        end
        local prefix = base .. ":"
        if headerKey:sub(1, #prefix) == prefix then
            local key = headerKey:sub(#prefix + 1)
            if DG.find(key) then
                DG.setCollapsed(key, not open, lane)
                return true
            end
        end
    end
    return false
end

-- Drops notices whose dungeon left the range or has nothing left to pick up; refreshes the counts.
function DG.prune(opts)
    local dropped = {}
    local level = (opts and opts.level) or DG.playerLevel() or DG.lastLevel
    for i = #DG.active, 1, -1 do
        local n = DG.active[i]
        local d = DG.find(n.key)
        local count = d and DG.inRange(d, level) and readyCount(d, level, opts) or 0
        if count == 0 then
            table.remove(DG.active, i)
            dropped[#dropped + 1] = n.key
        elseif count ~= n.count then
            n.count = count
            n.text = DG.noticeText(d.name, count)
        end
    end
    return dropped
end

-- "above" while the notice stack stays out of the top fifth of the screen; otherwise "below" the tracker.
-- trackerTop is the tracker's top edge measured up from the bottom of the screen.
function DG.placement(trackerTop, screenH, stackCount)
    if type(trackerTop) ~= "number" or type(screenH) ~= "number" or screenH <= 0 then
        return "free"
    end
    local count = stackCount or 1
    local stackH = count * DG.NOTICE_H + count * DG.GAP
    if screenH - (trackerTop + stackH) >= DG.TOP_MARGIN * screenH then
        return "above"
    end
    return "below"
end

-- Event entry point for the panel wiring: PLAYER_LEVEL_UP, PLAYER_REGEN_ENABLED, PLAYER_ENTERING_WORLD.
function DG.handleEvent(event, arg1, opts)
    if event == "PLAYER_LEVEL_UP" then
        return DG.onLevelUp(arg1, opts)
    elseif event == "PLAYER_REGEN_ENABLED" then
        return DG.flush(opts)
    elseif event == "PLAYER_ENTERING_WORLD" then
        DG.lastLevel = (opts and opts.level) or DG.playerLevel() or DG.lastLevel
        return {}
    end
    return {}
end

function DG.reset()
    DG.pending = {}
    DG.active = {}
    DG.lastLevel = nil
    DG.onNotice = nil
end

-- Saved instances -----------------------------------------------------------------------------

-- Reads the saved-instance list; each entry has name, id, reset (seconds) and the matching dungeon key.
function DG.savedInstances()
    local out = {}
    if not (GetNumSavedInstances and GetSavedInstanceInfo) then
        return out
    end
    local n = safe(GetNumSavedInstances)
    if type(n) ~= "number" then
        return out
    end
    for i = 1, n do
        local name, id, reset = safe(GetSavedInstanceInfo, i)
        if type(name) == "string" then
            local key
            for _, d in ipairs(DG.list()) do
                if d.name == name then
                    key = d.key
                    break
                end
            end
            out[#out + 1] = { name = name, id = id, reset = reset, key = key }
        end
    end
    return out
end

function DG.lockedOut(key)
    for _, s in ipairs(DG.savedInstances()) do
        if s.key == key and type(s.reset) == "number" and s.reset > 0 then
            return true
        end
    end
    return false
end
