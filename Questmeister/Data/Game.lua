-- Data/Game.lua: the Data tier's game edge. It is the only Data file that calls the client:
-- events, unit and quest reads, and the SavedVariables store (QUESTMEISTER_DB.playLog). It hands
-- plain tables to the pure Data files and the bus. Timers come from the bus scheduler that
-- Core/Boot.lua sets; no frame script runs every frame. Everything runs in pcall, so a client
-- change here can never stop the tracker.
--
-- Read-only: no protected call, no secure template, no hook, no Blizzard frame touched, and no
-- restricted event. The combat log event is restricted on Forever (registering it raises the
-- game's "blocked from an action" pop-up at load), so kills come from PARTY_KILL (our own
-- killing blow; a frame event on Forever, listed in its unit API documentation) and from the
-- kill XP chat line (CHAT_MSG_COMBAT_XP_GAIN), which names the mob. XP gains alone never make a
-- kill: gray kills give none, and exploration, gathering and item XP are not kills.
local ADDON, QM = ...
QM.Data = QM.Data or {}

local G = {
    POS_SECS = 5,          -- position sample period
    REMOVE_WAIT = 2,       -- seconds before a removed quest counts as abandoned
    XP_LAG = 1.5,          -- seconds an XP gain may trail the kill or turn-in it came from
    AFTER_COMBAT = 3,      -- seconds after combat ends that a kill XP still belongs to it
    KILL_GAP = 120,        -- seconds; a previous kill older than this does not start a kill's time
    UNIT_CACHE = 300,      -- mobs whose level and rank are remembered
    LOG_WAIT = 1,          -- seconds to gather quest log updates into one read
    BAG_STEP = 2,          -- free bag slots must change by this much to log a bag entry
    RESTED_STEP = 0.01,    -- part of a level the rested pool must move to log a rested entry
    ACTIONS_CAP = 10,      -- blocked or forbidden actions kept
    NAME_LAG = 300,        -- seconds a creature seen under a name still answers for that name
    started = false, errors = 0,
}
QM.Data.Game = G

-- Restricted events: never registered (tools/test_layers.lua checks every file for them).
G.RESTRICTED = { COMBAT_LOG_EVENT_UNFILTERED = true, COMBAT_LOG_EVENT = true }

local unpack = unpack or table.unpack
local function public(v)
    if QM.public then return QM.public(v) end
    return v
end
local function safe(fn, ...)
    if type(fn) ~= "function" then return nil end
    local r = { n = 0 }
    local function keep(...) r.n = select("#", ...) for i = 1, r.n do r[i] = select(i, ...) end end
    keep(pcall(fn, ...))
    if not r[1] then return nil end
    return unpack(r, 2, r.n)
end
local function num(v)
    v = public(v)
    return type(v) == "number" and v or tonumber(v)
end
local function str(v)
    v = public(v)
    return type(v) == "string" and v or nil
end

-- Clock: epoch seconds with sub-second steps from GetTime.
function G.Now()
    local g = num(safe(GetTime)) or 0
    if not G.base then G.base, G.g0 = num(safe(time)) or 0, g end
    return math.floor((G.base + (g - G.g0)) * 100 + 0.5) / 100
end

function G.Char() return QM.characterKey and safe(QM.characterKey) or nil end
function G.Level() return num(safe(UnitLevel, "player")) end

function G.Spot()
    local map = C_Map and num(safe(C_Map.GetBestMapForUnit, "player"))
    if not map then return nil end
    local pos = safe(C_Map.GetPlayerMapPosition, map, "player")
    local x, y
    if type(pos) == "table" and pos.GetXY then x, y = safe(pos.GetXY, pos) end
    x, y = num(x), num(y)
    if not (x and y) or x < 0 or x > 1 or y < 0 or y > 1 or (x == 0 and y == 0) then x, y = nil, nil end
    return { uiMapId = map, x = x, y = y }
end

-- The zone-level map for the player: a micro map or orphan map walks up to its parent; a zone
-- or a dungeon is kept. Sub-zone changes inside one zone give the same answer.
function G.ZoneMap()
    local map = C_Map and num(safe(C_Map.GetBestMapForUnit, "player"))
    for _ = 1, 5 do
        local info = map and safe(C_Map.GetMapInfo, map)
        local mapType = type(info) == "table" and num(info.mapType)
        local parent = type(info) == "table" and num(info.parentMapID)
        if not mapType or mapType < 5 or not parent or parent == 0 then break end
        map = parent
    end
    return map
end

-- World position { wx, wy, instance } of a map point (fractions 0-1), or nil.
function G.World(uiMapId, x, y)
    if not (C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then return nil end
    local vec = safe(CreateVector2D, x, y)
    if not vec then return nil end
    local ok, inst, pos = pcall(C_Map.GetWorldPosFromMapPos, uiMapId, vec)
    if not ok or type(pos) ~= "table" then return nil end
    local wx, wy
    if type(pos.GetXY) == "function" then wx, wy = safe(pos.GetXY, pos) else wx, wy = pos.x, pos.y end
    wx, wy = num(wx), num(wy)
    if not (wx and wy) then return nil end
    return wx, wy, num(inst)
end

-- The quests in reach for the optimizer: the pickups the Zone Feed offers today (every zone it
-- lists), with its travel minutes, score and rank, nearest first, at most max. Each row carries
-- its zone name and zone map (from the giver's area, else the Zone Feed group's area; rows of
-- the current zone fall back to the player's zone map). Second value: the player's zone map.
function G.Candidates(max)
    local zf = QM.ZF
    if not (zf and zf.zoneFeedCompute) then return nil end
    local rows = QM.readLiveQuestLog and safe(QM.readLiveQuestLog) or {}
    local ok, res = pcall(zf.zoneFeedCompute, rows)
    if not ok or type(res) ~= "table" or res.status ~= "ok" then return nil end
    local here = G.ZoneMap()
    local out = {}
    local function add(rec, current, zone, groupMap)
        if type(rec) ~= "table" or not num(rec.questID) then return end
        local giver = type(rec.giver) == "table" and rec.giver or nil
        local map = num(giver and (giver.uiMapId or giver.map)) or groupMap
        out[#out + 1] = { questId = num(rec.questID), minutes = num(rec.travel), how = str(rec.travelHow),
                          score = num(rec.score), rank = num(rec.rank), uiMapId = map, zone = str(zone or rec.zone),
                          current = current or nil }
    end
    local currentMap = num(res.uiMapId) or here
    for _, rec in ipairs(type(res.current) == "table" and res.current or {}) do add(rec, true, res.zone, currentMap) end
    for _, g in ipairs(type(res.others) == "table" and res.others or {}) do
        local groupMap = num(g.uiMapId)
        for _, rec in ipairs(type(g.rows) == "table" and g.rows or {}) do add(rec, false, g.zone, groupMap) end
    end
    table.sort(out, function(a, b) return (a.minutes or 99) < (b.minutes or 99) end)
    -- Apply the rules and eligibility before the nearest-N cutoff, so quests the rules
    -- reject cannot fill the list and starve the optimizer.
    if zf.filterCandidates then out = zf.filterCandidates(out) end
    max = num(max)
    if max then while #out > max do out[#out] = nil end end
    return out, here
end


function G.Store()
    local db = QM.db and safe(QM.db)
    if type(db) ~= "table" then return nil end
    db.playLog = QM.Data.History.Attach(db.playLog)
    return db.playLog
end

-- Stamps: talent build, addon version and quest data version, refreshed when they can change.
local function metadata(addon, field)
    local get = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    return str(safe(get, addon, field))
end
local function talents()
    local tabs = num(safe(GetNumTalentTabs)) or 0
    local out = {}
    for i = 1, tabs do
        local r = { safe(GetTalentTabInfo, i) }
        local points = num(r[3])
        if type(r[1]) ~= "string" and num(r[5]) then points = num(r[5]) end
        out[#out + 1] = { points = points or 0 }
    end
    return out
end
function G.RefreshStamps()
    G.talents = QM.Data.Player.Talents(talents())
    G.version = metadata(ADDON, "Version")
    G.db = "Questmeister"
end

local function freeBagSlots()
    local free, seen = 0, false
    local getFree = (C_Container and C_Container.GetContainerNumFreeSlots) or GetContainerNumFreeSlots
    for bag = 0, 4 do
        local n, family = safe(getFree, bag)
        n, family = num(n), num(family)
        if n and (family == nil or family == 0) then free, seen = free + n, true end
    end
    return seen and free or nil
end

-- A SessionEvent stamped with time, character, level, place, talents, versions and bag slots.
local function event(typ, fields)
    local ev = fields or {}
    ev.type, ev.t, ev.char = typ, G.Now(), G.Char()
    ev.level = ev.level or G.Level()
    if ev.uiMapId == nil then
        local s = G.Spot()
        if s then ev.uiMapId, ev.x, ev.y = s.uiMapId, s.x, s.y end
    end
    ev.talents, ev.version, ev.db = G.talents, G.version, G.db
    if ev.freeSlots == nil then ev.freeSlots = G.freeSlots end
    return ev
end
G.Stamp = function(ev)
    local typ = ev.type
    event(typ, ev)
    return ev
end

local function record(ev)
    if QM.Data.Port.env then QM.Data.Port.Record(ev) end
    return ev
end

-- The live api for Data/Sources/Player.lua.
local function completedSet()
    local list = C_QuestLog and safe(C_QuestLog.GetAllCompletedQuestIDs)
    if type(list) == "table" then return list end
    local set = safe(GetQuestsCompleted)
    return type(set) == "table" and set or {}
end
local function hearth()
    local getCd = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
    local start, duration = safe(getCd, 6948)
    start, duration = num(start) or 0, num(duration) or 0
    local left = 0
    if start > 0 and duration > 0 then left = math.max(0, start + duration - (num(safe(GetTime)) or 0)) end
    return { home = str(safe(GetBindLocation)), cooldown = left }
end
local function npcOf(guid)
    return tonumber(string.match(guid or "", "^%a+%-%d+%-%d+%-%d+%-%d+%-(%d+)"))
end
local function targetInfo()
    local guid = str(safe(UnitGUID, "target"))
    if not guid or not string.match(guid, "^Creature") then return nil end
    return { mobId = npcOf(guid), level = num(safe(UnitLevel, "target")), rank = str(safe(UnitClassification, "target")),
             dead = safe(UnitIsDead, "target") == true or nil }
end
G.api = {
    key = G.Char, level = G.Level, now = G.Now,
    xp = function() return num(safe(UnitXP, "player")) end,
    xpMax = function() return num(safe(UnitXPMax, "player")) end,
    rested = function() return num(safe(GetXPExhaustion)) or 0 end,
    spot = G.Spot,
    zone = function() return str(safe(GetRealZoneText)) end,
    questLog = function() return QM.readLiveQuestLog and safe(QM.readLiveQuestLog) or {} end,
    completed = completedSet, freeBagSlots = freeBagSlots, hearth = hearth, talents = talents,
    target = targetInfo,
    -- How many of each item are in the bags: { [itemId] = count }.
    bagItems = function()
        local getSlots = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
        local getId = (C_Container and C_Container.GetContainerItemID) or GetContainerItemID
        local getInfo = C_Container and C_Container.GetContainerItemInfo
        if type(getSlots) ~= "function" or (type(getId) ~= "function" and type(getInfo) ~= "function") then return nil end
        local out = {}
        for bag = 0, 4 do
            local slots = num(safe(getSlots, bag)) or 0
            for slot = 1, slots do
                local id, count
                if type(getInfo) == "function" then
                    local info = safe(getInfo, bag, slot)
                    if type(info) == "table" then id, count = num(info.itemID), num(info.stackCount) end
                end
                if not id and type(getId) == "function" then id = num(safe(getId, bag, slot)) end
                if id then out[id] = (out[id] or 0) + (count or 1) end
            end
        end
        return out
    end,
    -- Objective counts of any quest the client knows, in the log or not.
    objectiveNeeds = function(id)
        local objs = C_QuestLog and safe(C_QuestLog.GetQuestObjectives, id)
        if type(objs) ~= "table" or #objs == 0 then return nil end
        local need = {}
        for i, o in ipairs(objs) do need[i] = type(o) == "table" and num(o.numRequired) or nil end
        return need
    end,
    -- Objective types of any quest the client knows, in the log or not.
    objectiveTypes = function(id)
        local objs = C_QuestLog and safe(C_QuestLog.GetQuestObjectives, id)
        if type(objs) ~= "table" or #objs == 0 then return nil end
        local types = {}
        for i, o in ipairs(objs) do
            local t = type(o) == "table" and str(o.type) or nil
            if t and t ~= "" then types[i] = t end
        end
        return types
    end,
}

-- Mobs: level and rank by GUID, from target, mouseover and nameplates.
local units, unitCount = {}, 0
local names = {}   -- creature name -> { guid, at }: the latest creature seen under that name
local function remember(unit)
    local guid = str(safe(UnitGUID, unit))
    if not guid then return end
    if not units[guid] then
        if unitCount >= G.UNIT_CACHE then units, unitCount = {}, 0 end
        units[guid] = { level = num(safe(UnitLevel, unit)), rank = str(safe(UnitClassification, unit)) }
        unitCount = unitCount + 1
    end
    if string.match(guid, "^Creature") then
        local name = str(safe(UnitName, unit))
        if name then names[name] = { guid = guid, at = G.Now() } end
    end
end

-- Kill time: from combat start, or from the previous kill in the same fight, whichever is later.
-- Combat start is kept for a few seconds after combat ends, so a kill whose XP or chat
-- line arrives just after the fight still gets its time.
local function killSeconds(now)
    local start = G.combatAt
    if start and not G.inCombat and not (G.combatEndAt and now - G.combatEndAt <= G.AFTER_COMBAT) then start = nil end
    if G.lastKillAt and now - G.lastKillAt <= G.KILL_GAP and (not start or G.lastKillAt > start) then
        start = G.lastKillAt
    end
    if not start then return nil end
    local secs = now - start
    if secs <= 0 then return nil end
    return math.floor(secs * 100 + 0.5) / 100
end

local function mobLevelOf(mobId)
    -- Our compiled tables hold no mob levels yet.
    return nil
end

-- One kill, logged at once. source is "party" (our own killing blow, with the mob's GUID) or
-- "line" (the kill XP chat line, with the mob's name). The same kill seen by both sources is
-- logged once: the second source only fills in what the first did not know.
local function killed(source, guid, name, isPet)
    local now = G.Now()
    local k = G.lastKill
    if k and G.lastKillAt and now - G.lastKillAt <= G.XP_LAG and G.lastKillSource ~= source
       and not (guid and k.mobId and npcOf(guid) ~= k.mobId) then
        if guid and not k.mobId then
            local info = units[guid] or {}
            k.mobId = npcOf(guid)
            k.mobLevel = info.level or mobLevelOf(k.mobId)
            k.rank = info.rank
        end
        G.lastKillSource = "both"
        return k
    end
    local info = guid and units[guid] or {}
    local mobId = guid and npcOf(guid)
    local curMap = G.ZoneMap()
    local cyc
    if G.lastKillAt and G.lastKillMap == curMap then
        local dt = now - G.lastKillAt
        if dt > 0 and dt <= G.KILL_GAP then cyc = math.floor(dt * 100 + 0.5) / 100 end
    end
    local ev = { mobId = mobId, mobLevel = info.level or (mobId and mobLevelOf(mobId)), rank = info.rank,
                 killSeconds = killSeconds(now), cycleSeconds = cyc, uiMapId = curMap, pet = isPet and true or nil }
    if not guid and name then
        local seen = names[name]
        if seen and now - seen.at <= G.NAME_LAG then
            local s = units[seen.guid] or {}
            ev.mobId = npcOf(seen.guid)
            ev.mobLevel = s.level or (ev.mobId and mobLevelOf(ev.mobId))
            ev.rank = s.rank
        end
    end
    -- XP that arrived just before the kill was known belongs to it.
    local p = G.pendingXp
    if p and now - p.at <= G.XP_LAG then
        ev.xp, ev.rested = p.amount, p.rested
        G.pendingXp = nil
    end
    event("kill", ev)
    G.lastKill, G.lastKillAt, G.lastKillMap, G.lastKillSource = ev, now, curMap, source
    G.kills = (G.kills or 0) + 1
    return record(ev)
end

local function partyKill(attackerGUID, targetGUID)
    local attacker, target = str(attackerGUID), str(targetGUID)
    if not attacker or not target then return end
    if not string.match(target, "^Creature") then return end
    local isPet = false
    if attacker ~= G.playerGuid then
        if attacker ~= str(safe(UnitGUID, "pet")) then return end
        isPet = true
        G.petKillAt = G.Now()
    end
    if str(safe(UnitGUID, "target")) == target then remember("target")
    elseif isPet and str(safe(UnitGUID, "pettarget")) == target then remember("pettarget") end
    killed("party", target, nil, isPet)
end

-- The kill XP chat line, matched against the client's own format strings (COMBATLOG_XPGAIN_*),
-- so it reads the same in every language. Returns the mob's name and whether the line is a
-- shared group or raid kill.
local XP_KEYS = {
    { "COMBATLOG_XPGAIN_FIRSTPERSON", false }, { "COMBATLOG_XPGAIN_EXHAUSTION1", false },
    { "COMBATLOG_XPGAIN_EXHAUSTION2", false }, { "COMBATLOG_XPGAIN_EXHAUSTION4", false },
    { "COMBATLOG_XPGAIN_EXHAUSTION5", false },
}
local function patternOf(fmt)
    if type(fmt) ~= "string" then return nil end
    local out, i, n = { "^" }, 1, #fmt
    while i <= n do
        local c = fmt:sub(i, i)
        if c == "%" then
            local pos, spec = fmt:sub(i):match("^%%(%d)%$([sd])")
            if not spec then spec = fmt:sub(i):match("^%%([sd])") end
            if spec then
                out[#out + 1] = spec == "s" and "(.+)" or "%d+"
                i = i + (pos and 4 or 2)
            elseif fmt:sub(i + 1, i + 1) == "%" then
                out[#out + 1] = "%%"
                i = i + 2
            else
                return nil
            end
        else
            out[#out + 1] = c:match("%w") and c or ("%" .. c)
            i = i + 1
        end
    end
    out[#out + 1] = "$"
    return table.concat(out)
end
function G.KillLine(text)
    text = str(text)
    if not text then return nil end
    for _, k in ipairs(XP_KEYS) do
        for _, suffix in ipairs({ "", "_GROUP", "_RAID" }) do
            local pat = patternOf(rawget(_G, k[1] .. suffix))
            local name = pat and string.match(text, pat)
            if name then return name, suffix ~= "" end
        end
    end
    return nil
end

local function inGroup()
    local n = num(safe(GetNumGroupMembers)) or 0
    if n > 0 then return true end
    return safe(IsInGroup) == true or safe(IsInRaid) == true
end

-- A kill XP line: our own solo kill when we are not grouped and our pet did not just land the
-- killing blow. Shared lines, lines in a group, and pet kills are left alone.
local function xpLine(text)
    local name, shared = G.KillLine(text)
    if not name or shared or inGroup() then return end
    local now = G.Now()
    if G.petKillAt and now - G.petKillAt <= G.XP_LAG then return end
    killed("line", nil, name)
end

-- XP: the gain since the last read, credited to a turn-in or to a kill just logged, or held
-- briefly for a kill that is logged right after it. It never makes a kill by itself. The rested
-- part is what the rested pool lost.
local function xpUpdate()
    local cur, max = num(safe(UnitXP, "player")), num(safe(UnitXPMax, "player"))
    local pool = num(safe(GetXPExhaustion)) or 0
    if not cur then return end
    local prev, prevMax, prevPool = G.xp, G.xpMax, G.pool
    G.xp, G.xpMax, G.pool = cur, max, pool
    if not prev then return end
    local gain = cur - prev
    if gain < 0 and prevMax then gain = prevMax - prev + cur end
    if gain <= 0 then return end
    local now = G.Now()
    -- Flush any expired pending XP that was never claimed by a kill.
    if G.pendingXp and now - G.pendingXp.at > G.XP_LAG then
        local px = G.pendingXp
        G.pendingXp = nil
        record(event("xp", { amount = px.amount, source = "other", rested = px.rested, uiMapId = px.uiMapId }))
    end
    local restedPart = prevPool and math.max(0, math.min(gain, prevPool - pool)) or nil
    local spotMap = (G.Spot() or {}).uiMapId or G.ZoneMap()
    local x = { amount = gain, source = "other", level = G.Level() or 1, rested = restedPart,
                uiMapId = spotMap }
    local held = false
    if G.turnedAt and now - G.turnedAt <= G.XP_LAG then
        x.source, x.questId = "quest", G.turnedId
        G.turnedAt = nil
    elseif G.exploreXpAt and now - G.exploreXpAt <= G.XP_LAG then
        x.source = "explore"
        G.exploreXpAt = nil
    else
        local k = G.lastKill
        if k and G.lastKillAt and now - G.lastKillAt <= G.XP_LAG and not k.xp then
            x.source = "kill"
            k.xp, k.rested = gain, restedPart
            x.mobId, x.mobLevel, x.rank = k.mobId, k.mobLevel, k.rank
        elseif G.turnedAt == nil and (G.inCombat or (G.combatEndAt and now - G.combatEndAt <= G.AFTER_COMBAT)) then
            G.pendingXp = { amount = gain, rested = restedPart, at = now, uiMapId = spotMap }
            held = true
        end
    end
    if not held and x.source ~= "quest" and x.source ~= "kill" then
        record(event("xp", { amount = gain, source = x.source, rested = restedPart, uiMapId = spotMap }))
    end
    QM.Data.Port.Xp(x)
end

local function systemMsg(text)
    text = str(text)
    if not text then return end
    local pat = patternOf(rawget(_G, "ERR_ZONE_EXPLORED_XP"))
    if (pat and string.match(text, pat)) or string.find(string.lower(text), "discovered ", 1, true) then
        G.exploreXpAt = G.Now()
    end
end

-- Rested pool moves outside kills (resting, or a level-up).
local function restedUpdate()
    local pool = num(safe(GetXPExhaustion)) or 0
    local max = num(safe(UnitXPMax, "player")) or 0
    local last = G.loggedPool
    if last == nil then G.loggedPool = pool return end
    if max > 0 and math.abs(pool - last) >= max * G.RESTED_STEP then
        G.loggedPool = pool
        if not (G.lastKillAt and G.Now() - G.lastKillAt <= G.XP_LAG) then
            record(event("rested", { pool = pool }))
        end
    end
end

local function bagUpdate()
    local free = freeBagSlots()
    if not free then return end
    local last = G.loggedSlots
    G.freeSlots = free
    if last == nil then G.loggedSlots = free return end
    if math.abs(free - last) >= G.BAG_STEP then
        G.loggedSlots = free
        record(event("bag", { freeSlots = free }))
    end
end

-- Vendor: money gained while a merchant is open, logged once when it closes.
local function moneyNow() return num(safe(GetMoney)) end
local function merchantShow()
    G.lastKillAt, G.lastKillMap = nil, nil
    G.merchant = { money = moneyNow(), slots = freeBagSlots() }
end
local function merchantClosed()
    G.lastKillAt, G.lastKillMap = nil, nil
    local m = G.merchant
    G.merchant = nil
    if not m or not m.money then return end
    local gained = (moneyNow() or m.money) - m.money
    if gained > 0 then
        local slots = freeBagSlots()
        record(event("vendor", { money = gained, sold = (slots and m.slots) and math.max(0, slots - m.slots) or nil }))
    end
end

-- Objective progress: one read of the quest log, gathered from bursts of updates. Each rise of
-- an objective count is a progress entry with the seconds since the quest's previous action
-- (its last rise, or its accept), which Data/Rates.lua keys by character, map, band, talents and
-- objective type.
local function readProgress()
    G.logQueued = false
    local rows = QM.readLiveQuestLog and safe(QM.readLiveQuestLog)
    if type(rows) ~= "table" then return end
    local now = G.Now()
    G.best = G.best or {}
    G.lastAction = G.lastAction or {}
    for _, row in ipairs(rows) do
        local qid = row.questID
        local best = G.best[qid]
        local first = best == nil
        if first then
            best = {}
            G.best[qid] = best
        end
        for i, o in ipairs(type(row.objectives) == "table" and row.objectives or {}) do
            local v, b = num(o.have), best[i]
            if v and b and v > b and not first then
                local since = G.lastAction[qid]
                record(event("progress", { questId = qid, objNo = i, objType = str(o.type) or "other",
                                           uiMapId = G.ZoneMap(), class = G.class,
                                           count = v - b, need = num(o.need),
                                           seconds = since and math.floor((now - since) * 100 + 0.5) / 100 or nil }))
                G.lastAction[qid] = now
            end
            if v and (b == nil or v > b) then best[i] = v end
        end
        G.doneSeen = G.doneSeen or {}
        if row.isComplete == true and not G.doneSeen[qid] then
            G.doneSeen[qid] = true
            if not first then
                local logged = G.OpenElapsed(qid, now)
                record(event("complete", { questId = qid, uiMapId = G.ZoneMap(), loggedInSeconds = logged }))
            end
        elseif row.isComplete ~= true then
            G.doneSeen[qid] = nil
        end
    end
end

local function logUpdate()
    if G.logQueued then return end
    G.logQueued = true
    local sched = QM.Bus.scheduler
    if sched then sched.after(G.LOG_WAIT, function() pcall(readProgress) end) else readProgress() end
end

-- Turn-in: logged after QuestTimes has written its sample, so the quest's share time comes along.
local function turnedIn(qid, xp)
    G.turnedAt, G.turnedId = G.Now(), qid
    G.lastKillAt, G.lastKillMap = nil, nil
    G.recent = G.recent or {}
    G.recent[qid] = G.turnedAt
    if G.best then G.best[qid] = nil end
    if G.lastAction then G.lastAction[qid] = nil end
    local loggedSec = G.CloseOpenQuest(qid, G.turnedAt)
    local ev = event("turnin", { questId = qid, xp = num(xp), loggedInSeconds = loggedSec })
    local Own = QM.Data.Own
    local facts = Own and Own.Facts(qid)
    if facts then ev.objType, ev.objCount = Own.MainType(facts.objectives) end
    local function finish()
        local qt = QM.NAV and QM.NAV.QT
        local s = qt and qt.store and safe(qt.store)
        local list = type(s) == "table" and type(s.samples) == "table" and s.samples or {}
        for i = #list, math.max(1, #list - 4), -1 do
            local m = list[i]
            if type(m) == "table" and m.questID == qid and m.char == ev.char then
                ev.activeSeconds = m.shareSeconds
                ev.acceptedAt = m.acceptedAt
                break
            end
        end
        record(ev)
    end
    local sched = QM.Bus.scheduler
    if sched then sched.after(0.2, function() pcall(finish) end) else finish() end
end

local function removed(qid)
    local function finish()
        local t = G.recent and G.recent[qid]
        if t and G.Now() - t < 10 then return end
        if G.best then G.best[qid] = nil end
        if G.doneSeen then G.doneSeen[qid] = nil end
        G.CloseOpenQuest(qid)
        local store = QM.Data.Port.env and QM.Data.Port.env.store
        QM.Data.History.Abandon(store, G.Char(), qid)
        record(event("abandon", { questId = qid }))
    end
    local sched = QM.Bus.scheduler
    if sched then sched.after(G.REMOVE_WAIT, function() pcall(finish) end) else finish() end
end

local SPEED_AURA_BY_ID = {
    [5118] = "cheetah", [13159] = "pack", [2645] = "wolf",
    [2983] = "sprint", [8696] = "sprint", [11305] = "sprint",
    [783] = "travel", [40120] = "cheetah",
}
local SPEED_AURA_BY_NAME = {
    ["aspect of the cheetah"] = "cheetah",
    ["aspect of the pack"] = "pack",
    ["ghost wolf"] = "wolf",
    ["travel form"] = "travel",
    ["sprint"] = "sprint",
}

-- Logged-in play clock per character (advances only while logged in, never across offline gaps).
function G.PlayClock(now)
    now = now or G.Now()
    local store = QM.Data.Port.env and QM.Data.Port.env.store
    local char = G.Char()
    if type(store) ~= "table" or not char then return 0 end
    store.playClock = type(store.playClock) == "table" and store.playClock or {}
    local cur = tonumber(store.playClock[char]) or 0
    if G.playClockAt and now > G.playClockAt then
        cur = cur + (now - G.playClockAt)
        store.playClock[char] = math.floor(cur * 100 + 0.5) / 100
    end
    G.playClockAt = now
    return store.playClock[char] or cur
end

function G.MarkOpenQuest(qid, now)
    local store = QM.Data.Port.env and QM.Data.Port.env.store
    local char = G.Char()
    if type(store) ~= "table" or not char or not qid then return end
    store.openQuests = type(store.openQuests) == "table" and store.openQuests or {}
    store.openQuests[char] = type(store.openQuests[char]) == "table" and store.openQuests[char] or {}
    store.openQuests[char][qid] = { acceptedPlay = G.PlayClock(now), acceptedAt = now or G.Now() }
end

function G.OpenElapsed(qid, now)
    local store = QM.Data.Port.env and QM.Data.Port.env.store
    local char = G.Char()
    local open = type(store) == "table" and type(store.openQuests) == "table"
                 and type(store.openQuests[char]) == "table" and store.openQuests[char][qid]
    if type(open) ~= "table" or type(open.acceptedPlay) ~= "number" then return nil end
    local elapsed = G.PlayClock(now) - open.acceptedPlay
    if elapsed < 0 then elapsed = 0 end
    return math.floor(elapsed * 100 + 0.5) / 100
end

function G.CloseOpenQuest(qid, now)
    local elapsed = G.OpenElapsed(qid, now)
    local store = QM.Data.Port.env and QM.Data.Port.env.store
    local char = G.Char()
    if type(store) == "table" and type(store.openQuests) == "table" and type(store.openQuests[char]) == "table" then
        store.openQuests[char][qid] = nil
    end
    return elapsed
end

-- Movement form from read-only client state: ghost, flight, transport (boat/zeppelin), mount,
-- speed aura (cheetah/pack/wolf/travel/sprint), or walk.
-- Scans helpful player auras once per UNIT_AURA / mount change and caches the movement form
-- so the 5-second position ticker stays O(1).
function G.RefreshMoveAura()
    local found
    if C_UnitAuras and type(C_UnitAuras.GetAuraDataByIndex) == "function" then
        for i = 1, 40 do
            local a = safe(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
            if type(a) ~= "table" then break end
            local id = num(a.spellId)
            local name = str(a.name)
            local code = (id and SPEED_AURA_BY_ID[id]) or (name and SPEED_AURA_BY_NAME[string.lower(name)])
            if code then found = code break end
        end
    elseif type(UnitBuff) == "function" then
        for i = 1, 40 do
            local name, _, _, _, _, _, _, _, _, spellId = safe(UnitBuff, "player", i)
            if not name then break end
            local id = num(spellId)
            local sname = str(name)
            local code = (id and SPEED_AURA_BY_ID[id]) or (sname and SPEED_AURA_BY_NAME[string.lower(sname)])
            if code then found = code break end
        end
    end
    G.cachedAuraForm = found
    return found
end

function G.MoveForm()
    if safe(UnitIsGhost, "player") == true or safe(UnitIsDeadOrGhost, "player") == true then
        return "ghost"
    end
    if safe(UnitOnTaxi, "player") == true then
        return "flight"
    end
    if safe(UnitInVehicle, "player") == true then
        return "transport"
    end
    if safe(IsMounted) == true then
        return "mount"
    end
    if G.cachedAuraForm then
        return G.cachedAuraForm
    end
    local speed = num(safe(GetUnitSpeed, "player"))
    if speed and speed > 14 then
        return "transport"
    end
    return "walk"
end

local function collectLootQuestItems()
    local n = num(safe(GetNumLootItems)) or 0
    if n <= 0 then return nil end
    local ids, seen = {}, {}
    for i = 1, n do
        local _, _, _, _, _, _, isQuestItem, questId = safe(GetLootSlotInfo, i)
        if isQuestItem or (type(questId) == "number" and questId > 0) then
            local link = str(safe(GetLootSlotLink, i))
            local itemId = link and tonumber(string.match(link, "item:(%d+)"))
            if itemId and not seen[itemId] then
                seen[itemId] = true
                ids[#ids + 1] = itemId
            end
        end
    end
    return #ids > 0 and ids or nil
end

local function lootOpened()
    G.lootAt = G.Now()
    G.lootItems = collectLootQuestItems()
end

local function lootClosed()
    if not G.lootAt then return end
    local secs = math.floor(math.max(0, G.Now() - G.lootAt) * 100 + 0.5) / 100
    local items = G.lootItems
    G.lootAt, G.lootItems = nil, nil
    record(event("loot", { seconds = secs, uiMapId = G.ZoneMap(), items = items }))
end

local function samplePosition()
    G.PlayClock()
    local s = G.Spot()
    if not s or not s.x then return end
    local ev = { type = "pos", t = G.Now(), char = G.Char(), uiMapId = s.uiMapId, x = s.x, y = s.y,
                 form = G.MoveForm() }
    if QM.Data.History.KeepPosition(G.lastPos, ev) then
        G.lastPos = ev
        record(ev)
    end
end

-- Zone: only a real change of zone-level map (not a sub-zone, a reload or a loading screen
-- back into the same zone). The entry carries the level range of the zone's quests.
local function zoneCheck()
    local map = G.ZoneMap()
    if not map or map == G.zoneMap then return end
    local first = G.zoneMap == nil
    G.zoneMap = map
    if first then return end
    G.lastKillAt, G.lastKillMap = nil, nil
    local Own = QM.Data.Own
    local range = Own and Own.ZoneRange(map)
    record(event("zone", { uiMapId = map, zone = str(safe(GetRealZoneText)), zoneMin = range and range.min,
                           zoneMax = range and range.max }))
end

-- Guide favor: the public table, or a private one another addon sets as QuestmeisterGuideFavor.
function G.LoadFavor()
    local private = rawget(_G, "QuestmeisterGuideFavor")
    if type(private) == "table" and private ~= G.favorTable then
        G.favorTable = private
        QM.Data.Port.LoadFavor(private, "private")
    elseif not G.favorTable then
        G.favorTable = QM.Data.GuideFavorData
        QM.Data.Port.LoadFavor(QM.Data.GuideFavorData, "public")
    end
end

-- Blocked or forbidden actions charged to this addon: kept silently (last ACTIONS_CAP) in
-- QUESTMEISTER_DB.actionLog with the time, the function the game named and the stack. Entries
-- seen before the saved variables load wait in memory.
G.pendingActions = {}
local function actionBlocked(eventName, addon, func)
    if addon ~= ADDON then return end
    local stack = debugstack and safe(debugstack, 2, 20, 10) or nil
    local entry = { t = G.Now(), event = eventName, func = tostring(func), stack = type(stack) == "string" and stack or nil,
                    version = G.version }
    local pend = G.pendingActions
    pend[#pend + 1] = entry
    G.FlushActions()
end
function G.FlushActions()
    local db = QM.db and safe(QM.db)
    if not G.savedReady or type(db) ~= "table" then return end
    db.actionLog = type(db.actionLog) == "table" and db.actionLog or {}
    local list = db.actionLog
    for _, e in ipairs(G.pendingActions) do list[#list + 1] = e end
    G.pendingActions = {}
    while #list > G.ACTIONS_CAP do table.remove(list, 1) end
end

-- The login entry: XP, rested pool, quest log with progress, completed count (the list itself is
-- kept once per character), and whether this is a fresh login or a reload.
local function loginEntry(isLogin, isReload)
    if G.loggedIn then return end
    G.loggedIn = true
    local store = QM.Data.Port.env and QM.Data.Port.env.store
    local key = G.Char()
    local completedCount = QM.Data.History.SetCompleted(store, key, completedSet())
    local quests = {}
    local rows = QM.readLiveQuestLog and safe(QM.readLiveQuestLog) or {}
    for _, row in ipairs(type(rows) == "table" and rows or {}) do
        local p = {}
        for i, o in ipairs(type(row.objectives) == "table" and row.objectives or {}) do p[i] = num(o.have) or false end
        quests[#quests + 1] = { id = row.questID, p = p, done = row.isComplete == true or nil }
    end
    G.playClockAt = G.Now()
    G.xp, G.xpMax, G.pool = num(safe(UnitXP, "player")), num(safe(UnitXPMax, "player")), num(safe(GetXPExhaustion)) or 0
    G.loggedPool = G.pool
    record(event("login", { xpNow = G.xp, xpMax = G.xpMax, pool = G.pool, quests = quests,
                            completedCount = completedCount,
                            session = (isReload and not isLogin) and "reload" or "login" }))
end

local function login()
    if G.started then return end
    G.started = true
    G.savedReady = true
    G.FlushActions()
    G.playerGuid = str(safe(UnitGUID, "player"))
    G.class = str(select(2, safe(UnitClass, "player")))
    pcall(G.RefreshStamps)
    G.freeSlots = freeBagSlots()
    G.loggedSlots = G.freeSlots
    QM.Data.Port.Start({ playerApi = G.api, store = G.Store(), charKey = G.Char,
                         stamp = G.Stamp, candidates = G.Candidates, world = G.World, spot = G.Spot, crossings = G.Crossings })
    G.LoadFavor()
    G.zoneMap = G.ZoneMap()
    local sched = QM.Bus.scheduler
    if sched and sched.ticker then
        G.ticker = sched.ticker(G.POS_SECS, function() pcall(samplePosition) end)
    end
    -- Zone level ranges come directly from our own compiled tables (QM.Data.Own).
end

-- Sea crossings between the continents the player's faction can use (FlightData.lua QM.NAV_SEA),
-- each dock as a spot with its world position, for routes to the other continent.
G.seaCache = nil
function G.Crossings()
    local F = QM.NAV and QM.NAV.Fly
    local sea = F and F.sea
    if type(sea) ~= "table" or type(sea.links) ~= "table" then return nil end
    local fac = str(safe(UnitFactionGroup, "player"))
    local f = fac == "Horde" and "H" or (fac == "Alliance" and "A" or nil)
    local key = f or "?"
    if G.seaCache and G.seaCache.key == key then return G.seaCache.list end
    local AM = QM.Data and QM.Data.AreaMaps
    local function dock(d)
        if not (f == nil or (d.f or "AH"):find(f, 1, true)) then return nil end
        local map = AM and AM.UiMapForArea and num(AM.UiMapForArea(d.area))
        if not map then return nil end
        local spot = { uiMapId = map, areaId = d.area, x = d.x / 100, y = d.y / 100, name = d.name }
        if QM.Data and QM.Data.Stamp then QM.Data.Stamp(spot) end
        if not spot.world then return nil end
        return spot
    end
    local list = {}
    for _, l in ipairs(sea.links) do
        local a, b = dock(l[1]), dock(l[2])
        if a and b and a.world.instance ~= b.world.instance then
            list[#list + 1] = { a = a, b = b, ride = tonumber(l.ride) or 4 }
        end
    end
    if #list == 0 then return nil end
    G.seaCache = { key = key, list = list }
    return list
end

-- Flight points: read this character's known flight points on every continent (NAV.Fly.Refresh:
-- C_TaxiMap per continent plus the open flight map, merged per character). More known than at the
-- last reading means a flight point was learned, and TaxiLearned goes out. Also called when
-- TaxiLearned would be refreshed from outside (login).
function G.RefreshTaxi()
    local F = QM.NAV and QM.NAV.Fly
    local known, count = {}, 0
    if F and F.Refresh and F.charTaxi then
        pcall(F.Refresh)
        local t = F.charTaxi()
        for name in pairs(t and t.nodes or {}) do known[name] = true count = count + 1 end
    else
        local n = NumTaxiNodes and num(safe(NumTaxiNodes)) or 0
        for i = 1, n do
            local t = str(safe(TaxiNodeGetType, i))
            local name = str(safe(TaxiNodeName, i))
            if name and (t == "REACHABLE" or t == "CURRENT" or t == "DISTANT") then known[name] = true count = count + 1 end
        end
    end
    if count == 0 then return end
    local db = QM.db and safe(QM.db)
    local char = G.Char() or "?"
    local seen = type(db) == "table" and type(db.taxiCounts) == "table" and db.taxiCounts or {}
    if type(db) == "table" then db.taxiCounts = seen end
    local before = seen[char] or G.taxiCount
    seen[char], G.taxiCount = count, count
    if before and count > before then
        local fac = str(safe(UnitFactionGroup, "player"))
        QM.Data.Port.TaxiLearned({ faction = fac == "Horde" and "H" or "A", knownTaxi = known })
    end
end
local function taxiOpened() G.RefreshTaxi() end

local handlers = {
    TAXIMAP_OPENED = taxiOpened,
    ADDON_LOADED = function(name)
        if name == ADDON then
            G.savedReady = true
            G.FlushActions()
        end
        if G.started then G.LoadFavor() end
    end,
    PLAYER_LOGIN = login,
    PLAYER_ENTERING_WORLD = function(isLogin, isReload)
        if not G.started then login() end
        if G.deadAt and not safe(UnitIsDeadOrGhost, "player") then G.deadAt = nil end
        loginEntry(isLogin == true, isReload == true)
        zoneCheck()
        if G.started then pcall(G.RefreshTaxi) end
        if G.started then pcall(G.RefreshFaction) end
        pcall(G.RefreshMoveAura)
    end,
    PLAYER_LOGOUT = function()
        if G.started then
            G.PlayClock()
            G.playClockAt = nil
            G.lastKillAt, G.lastKillMap = nil, nil
            record(event("logout"))
        end
    end,
    ADDON_ACTION_BLOCKED = function(addon, func) actionBlocked("ADDON_ACTION_BLOCKED", addon, func) end,
    ADDON_ACTION_FORBIDDEN = function(addon, func) actionBlocked("ADDON_ACTION_FORBIDDEN", addon, func) end,
    PLAYER_DEAD = function()
        if G.deadAt then return end
        G.deadAt = G.Now()
        G.lastKillAt, G.lastKillMap = nil, nil
        record(event("death"))
    end,
    PLAYER_ALIVE = function()
        if G.deadAt and not safe(UnitIsDeadOrGhost, "player") then
            local ev = event("revive", { activeSeconds = G.Now() - G.deadAt })
            G.deadAt = nil
            record(ev)
        end
    end,
    PLAYER_REGEN_DISABLED = function()
        G.inCombat, G.combatAt = true, G.Now()
        remember("target")
    end,
    PLAYER_REGEN_ENABLED = function()
        G.inCombat, G.combatEndAt = false, G.Now()
    end,
    PARTY_KILL = partyKill,
    CHAT_MSG_COMBAT_XP_GAIN = xpLine,
    CHAT_MSG_SYSTEM = systemMsg,
    LOOT_OPENED = lootOpened,
    LOOT_CLOSED = lootClosed,
    PLAYER_XP_UPDATE = xpUpdate,
    UPDATE_EXHAUSTION = restedUpdate,
    PLAYER_LEVEL_UP = function(level)
        record(event("level", { level = num(level) }))
    end,
    ZONE_CHANGED_NEW_AREA = zoneCheck,
    BAG_UPDATE_DELAYED = bagUpdate,
    MERCHANT_SHOW = merchantShow,
    MERCHANT_CLOSED = merchantClosed,
    CHARACTER_POINTS_CHANGED = function() pcall(G.RefreshStamps) end,
    UNIT_AURA = function(unit) if unit == "player" then pcall(G.RefreshMoveAura) end end,
    PLAYER_MOUNT_DISPLAY_CHANGED = function() pcall(G.RefreshMoveAura) end,
    QUEST_ACCEPTED = function(a, b)
        local qid = num(b) or num(a)
        if not qid then return end
        local store = QM.Data.Port.env and QM.Data.Port.env.store
        QM.Data.History.Unabandon(store, G.Char(), qid)
        local now = G.Now()
        G.lastAction = G.lastAction or {}
        G.lastAction[qid] = now
        G.MarkOpenQuest(qid, now)
        G.lastKillAt, G.lastKillMap = nil, nil
        record(event("accept", { questId = qid, loggedInSeconds = 0 }))
    end,
    QUEST_LOG_UPDATE = logUpdate,
    QUEST_TURNED_IN = function(qid, xp)
        qid = num(qid)
        if qid then turnedIn(qid, xp) end
    end,
    QUEST_REMOVED = function(qid)
        qid = num(qid)
        if qid then removed(qid) end
    end,
    PLAYER_TARGET_CHANGED = function() remember("target") end,
    UPDATE_MOUSEOVER_UNIT = function() remember("mouseover") end,
    NAME_PLATE_UNIT_ADDED = function(unit) if type(unit) == "string" then remember(unit) end end,
}
-- PLAYER_UNGHOST revives the same way as PLAYER_ALIVE.
handlers.PLAYER_UNGHOST = handlers.PLAYER_ALIVE
G.handlers = handlers

function G.RefreshFaction()
    local ZF = QM.ZF
    local side
    if ZF and type(ZF.zoneFeedPlayerIdentity) == "function" then
        side = ZF.zoneFeedPlayerIdentity()
    else
        local fac = str(safe(UnitFactionGroup, "player"))
        side = fac == "Horde" and "H" or (fac == "Alliance" and "A" or nil)
    end
    local Own = QM.Data and QM.Data.Own
    if Own and side == Own.playerSide then
        return
    end
    if Own then
        Own.playerSide = side
    end
    if Own and Own.Reset then
        Own.Reset()
    end
    if ZF and ZF.zoneFeedForgetFaction then
        ZF.zoneFeedForgetFaction()
    elseif QM.NAV then
        QM.NAV.finCache = {}
    end
end

function G.Start()
    G.RefreshFaction()
    if G.frame or type(CreateFrame) ~= "function" then return end
    local frame = safe(CreateFrame, "Frame")
    if not frame then return end
    G.frame = frame
    for name in pairs(handlers) do
        if not G.RESTRICTED[name] then
            G.registered = G.registered or {}
            G.registered[name] = pcall(frame.RegisterEvent, frame, name) and true or false
        end
    end
    frame:SetScript("OnEvent", function(_, name, ...)
        local fn = handlers[name]
        if not fn then return end
        local ok, err = pcall(fn, ...)
        if not ok then
            G.errors = G.errors + 1
            G.lastError = name .. ": " .. tostring(err)
        end
    end)
end
