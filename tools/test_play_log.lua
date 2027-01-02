-- Play log under a fake client: the quest timing split (share time no longer 0 at turn-in), the new
-- sample fields, and Data/Game.lua turning client events into stored, announced log entries. The
-- fake client refuses restricted events the way the game does (a registration is an error popup).
-- Usage: lua5.1 tools/test_play_log.lua <repo>

local REPO = arg[1] or "."
local passed, failed = 0, 0
local function ok(cond, name)
    if cond then passed = passed + 1 io.write("PASS ", name, "\n")
    else failed = failed + 1 io.write("FAIL ", name, "\n") end
end

-- A small fake client.
local now = 1000
local frames, timers, tickers = {}, {}, {}
function GetTime() return now end
time = function() return 1800000000 + math.floor(now) end
local RESTRICTED = { ["COMBAT_LOG_EVENT_" .. "UNFILTERED"] = true, ["COMBAT_LOG_" .. "EVENT"] = true }
local forbidden = {}
function CreateFrame()
    local f = { events = {} }
    function f.RegisterEvent(self, e)
        if RESTRICTED[e] then forbidden[#forbidden + 1] = e error("ADDON_ACTION_FORBIDDEN") end
        self.events[e] = true
    end
    function f.SetScript(self, what, fn) self[what] = fn end
    frames[#frames + 1] = f
    return f
end
C_Timer = {
    After = function(secs, fn) timers[#timers + 1] = { at = now + secs, fn = fn } end,
    NewTicker = function(secs, fn) local tk = { secs = secs, fn = fn, next = now + secs } tickers[#tickers + 1] = tk return tk end,
}
local function fire(e, ...)
    for _, f in ipairs(frames) do
        if f.events[e] and f.OnEvent then f.OnEvent(f, e, ...) end
    end
end
local function advance(secs)
    local stop = now + secs
    while true do
        local nextAt, pick, isTicker = stop, nil, false
        for i, tm in ipairs(timers) do if tm.at <= nextAt then nextAt, pick, isTicker = tm.at, i, false end end
        for i, tk in ipairs(tickers) do if tk.next <= nextAt then nextAt, pick, isTicker = tk.next, i, true end end
        if not pick then break end
        now = nextAt
        if isTicker then
            local tk = tickers[pick]
            tk.next = tk.next + tk.secs
            tk.fn()
        else
            local tm = table.remove(timers, pick)
            tm.fn()
        end
    end
    now = stop
end
local level, xp, xpMax = 20, 1000, 20000
local mapX, mapY, uiMap = 0.40, 0.50, 1429
function UnitLevel() return level end
function UnitXP() return xp end
function UnitXPMax() return xpMax end
local pool = 300
function GetXPExhaustion() return pool end
local money, freeSlots = 1000, { 10, 4, 0, 0, 0 }
function GetMoney() return money end
C_Container = { GetContainerNumFreeSlots = function(bag) return freeSlots[bag + 1], 0 end }
function GetNumTalentTabs() return 3 end
function GetTalentTabInfo(i) return "Tab" .. i, "icon", ({ 0, 21, 2 })[i] end
C_AddOns = { GetAddOnMetadata = function(addon, field)
    if field == "Version" then return addon == "Questmeister" and "0.2.7.39" or (addon == "Outside" and "9.1.0" or nil) end
end }
function debugstack() return "Interface/AddOns/Questmeister/Data/Game.lua:1: in function" end
function UnitIsDead(unit) return unit == "target" and targetDead or false end
local targetGuid = "Creature-0-1-2-3-299-0000A1"
local NAMES = { [299] = "Kobold Worker", [301] = "Kobold Tunneler", [305] = "Young Wolf" }
function UnitGUID(unit)
    if unit == "player" then return "Player-1-0000ABCD" end
    if unit == "target" then return targetGuid end
    if unit == "pet" then return petGuid end
end
function UnitName(unit)
    local g = UnitGUID(unit)
    local id = g and tonumber(string.match(g, "%-(%d+)%-%x+$"))
    return id and NAMES[id] or nil
end
function UnitClass() return "Shaman", "SHAMAN" end
COMBATLOG_XPGAIN_FIRSTPERSON = "%s dies, you gain %d experience."
COMBATLOG_XPGAIN_FIRSTPERSON_GROUP = "%s dies, you gain %d experience. (+%d group bonus)"
COMBATLOG_XPGAIN_EXHAUSTION1 = "%s dies, you gain %d experience. (%s exp %s bonus)"
function UnitClassification() return "elite" end
local dead = false
function UnitIsDeadOrGhost() return dead end
function GetRealZoneText() return "Elwynn Forest" end
local MICRO = { [9001] = 1429 }
C_Map = {
    GetMapInfo = function(id)
        if MICRO[id] then return { mapID = id, mapType = 5, parentMapID = MICRO[id] } end
        return { mapID = id, mapType = 3, parentMapID = 1415 }
    end,
    GetBestMapForUnit = function() return uiMap end,
    GetPlayerMapPosition = function() return { GetXY = function() return mapX, mapY end } end,
}
C_QuestLog = { GetQuestObjectives = function() return nil end, IsComplete = function() return false end }

-- The legacy pieces QuestTimes and Game read.
local rows = {}
local DB = {}
QUESTMEISTER_DB = DB
local otherStore = {}
local QM = {
    NAV = {}, asNumber = tonumber, log = function() end, public = function(v) return v end,
    characterKey = function() return "Knore-Forever" end, db = function() return useOther and otherStore or DB end,
    playerLevelNow = function() return level end,
    pcallVal = function(f, ...) local r = { pcall(f, ...) } if r[1] then return unpack(r, 2) end end,
    readLiveQuestLog = function() return rows end,
    ZF = { zoneFeedPlayerSpot = function() return uiMap, mapX, mapY end, mapName = function() return "Elwynn Forest" end },
}
local function loadIn(file)
    local chunk, err = loadfile(REPO .. "/Questmeister/" .. file)
    assert(chunk, err)
    chunk("Questmeister", QM)
end
loadIn("QuestTimes.lua")
for _, file in ipairs({ "Core/Events.lua", "Core/Bus.lua", "Data/Entities.lua", "Data/Rates.lua", "Data/History.lua",
                        "Data/GuideFavorData.lua", "Data/Sources/GuideFavor.lua", "Data/Gen/Manifest.lua", "Data/Gen/Lookups.lua", "Data/Sources/Own.lua",
                        "Data/Sources/Player.lua", "Data/Data.lua", "Data/Game.lua", "Core/Boot.lua" }) do
    loadIn(file)
end
local E, Bus, Q = QM.Entities, QM.Bus, QM.NAV.QT
ok(#forbidden == 0, "no restricted event is ever registered (" .. table.concat(forbidden, ",") .. ")")
local G = QM.Data.Game
local restrictedHandled = false
for name in pairs(G.handlers) do if RESTRICTED[name] then restrictedHandled = true end end
ok(not restrictedHandled, "no handler for a restricted event")

-- A forbidden action before the saved variables load waits, then is kept silently.
useOther = true
fire("ADDON_ACTION_FORBIDDEN", "Questmeister", "UNKNOWN()")
fire("ADDON_ACTION_FORBIDDEN", "OtherAddon", "UNKNOWN()")
ok(DB.actionLog == nil and #G.pendingActions == 1, "only our own blocked actions are noted, held until saved variables load")
fire("ADDON_LOADED", "Questmeister")
useOther = nil
ok(otherStore.actionLog and #otherStore.actionLog == 1 and DB.actionLog == nil, "the action log goes through the addon's store accessor")
DB.actionLog = otherStore.actionLog
ok(DB.actionLog and #DB.actionLog == 1 and DB.actionLog[1].func == "UNKNOWN()" and DB.actionLog[1].event == "ADDON_ACTION_FORBIDDEN"
   and DB.actionLog[1].stack:match("Game.lua") and DB.actionLog[1].t, "forbidden action kept with time, function and stack")
for _ = 1, 12 do fire("ADDON_ACTION_BLOCKED", "Questmeister", "CastSpellByName()") end
ok(#DB.actionLog == 10 and DB.actionLog[10].event == "ADDON_ACTION_BLOCKED", "action log capped at the last ten")
Bus.validate = function(e, p) if e.payload and p ~= nil then return E.Check(e.payload, p) end return true end
ok(Bus.scheduler ~= nil and QM.Data.Game.frame ~= nil, "Boot set the scheduler and started the game edge")

local heard = {}
for _, name in ipairs({ "TelemetryRecorded", "PlayerDied", "PlayerRevived", "MobKilled", "ZoneEntered", "XpGained" }) do
    Bus.Subscribe("Logic", name, function(p) heard[name] = (heard[name] or 0) + 1 end)
end

fire("PLAYER_LOGIN")
rows = { { questID = 7, isComplete = false, objectives = { { have = 3, need = 8 }, { have = 0, need = 1 } } } }
fire("PLAYER_ENTERING_WORLD", true, false)
local L = DB.playLog.events[1]
ok(type(DB.playLog) == "table" and L.type == "login", "login entry stored in QUESTMEISTER_DB.playLog")
ok(L.xpNow == 1000 and L.xpMax == 20000 and L.pool == 300 and L.session == "login", "login entry: XP, rested pool and fresh login")
ok(L.quests[1].id == 7 and L.quests[1].p[1] == 3 and L.quests[1].p[2] == 0 and L.completedCount, "login entry: quest log with progress")
ok(L.talents == "0/21/2" and L.version == "0.2.7.39" and L.db == "Questmeister" and L.freeSlots == 14, "entries stamped with talents, versions and bag slots")
fire("PLAYER_ENTERING_WORLD", false, false)
local logins = 0
for _, e in ipairs(DB.playLog.events) do if e.type == "login" or e.type == "zone" then logins = logins + 1 end end
ok(logins == 1, "a loading screen in the same zone logs no login or zone entry")

-- Three quests: one whose count read flaps, one that sits still, one with no objectives.
local function setLog(flap)
    rows = {
        { questID = 1, isComplete = false, objectives = { { have = flap, need = 8 } } },
        { questID = 2, isComplete = false, objectives = { { have = 2, need = 5 } } },
        { questID = 3, isComplete = true, objectives = {} },
    }
end
setLog(0)
Q.tick()
for _, id in ipairs({ 1, 2, 3 }) do fire("QUEST_ACCEPTED", id) end
for i = 1, 60 do
    setLog((i % 2 == 0) and 3 or nil)
    now = now + 5
    Q.tick()
end
local act = Q.mine()
ok(act[1].share > 0 and act[2].share > 0 and act[3].share > 0, "every quest in the log gets share time")
local total = act[1].share + act[2].share + act[3].share
ok(math.abs(total - 300) < 1e-6, "share time adds up to the time played (" .. total .. ")")
ok(act[2].share >= 50 and act[3].share >= 50, "still and no-objective quests are not starved")

local function last(typ)
    local found
    for _, e in ipairs(DB.playLog.events) do if e.type == typ then found = e end end
    return found
end
-- Kills without the combat log: our own killing blow (PARTY_KILL) and the kill XP chat line.
ok(G.registered and G.registered.PARTY_KILL == true and G.registered.CHAT_MSG_COMBAT_XP_GAIN == true,
   "the killing-blow event and the kill XP line are registered")
fire("PLAYER_TARGET_CHANGED")
fire("PLAYER_REGEN_DISABLED")
now = now + 12
fire("PARTY_KILL", "Player-1-0000ABCD", "Creature-0-1-2-3-299-0000A1")
fire("CHAT_MSG_COMBAT_XP_GAIN", "Kobold Worker dies, you gain 95 experience.")
xp, pool = xp + 95, pool - 50
fire("PLAYER_XP_UPDATE")
local kill = last("kill")
ok(kill and kill.mobId == 299 and kill.mobLevel == 20 and kill.rank == "elite" and kill.xp == 95, "kill logged with mob id, level, rank and XP")
ok(kill.killSeconds == 12 and kill.rested == 50, "kill time from combat start; rested part of its XP")
local function killCount()
    local n = 0
    for _, e in ipairs(DB.playLog.events) do if e.type == "kill" then n = n + 1 end end
    return n
end
ok(killCount() == 1, "the killing blow and its XP line are one kill")
fire("PARTY_KILL", "Pet-0-1-2-3-4-0000B2", "Creature-0-1-2-3-300-0000A2")
fire("PARTY_KILL", "Player-1-0000ABCD", "Player-1-0000FFFF")
ok(killCount() == 1, "a pet's or another player's killing blow is not our kill")
-- Another mob dies while the old target (299, dead) is still selected: the XP line names it.
targetGuid, targetDead = "Creature-0-1-2-3-305-0000A5", false
fire("PLAYER_TARGET_CHANGED")
now = now + 8
fire("CHAT_MSG_COMBAT_XP_GAIN", "Young Wolf dies, you gain 90 experience. (45 exp Rested bonus)")
xp = xp + 90
fire("PLAYER_XP_UPDATE")
local k2 = last("kill")
ok(k2 ~= kill and k2.xp == 90 and k2.killSeconds == 8 and k2.mobId == 305, "a kill seen by its XP line names that mob, timed from the last kill")
targetGuid, targetDead = "Creature-0-1-2-3-299-0000A1", true
fire("PLAYER_REGEN_ENABLED")
now = now + 1
fire("PARTY_KILL", "Player-1-0000ABCD", "Creature-0-1-2-3-301-0000A3")
local k3 = last("kill")
ok(k3 ~= k2 and k3.mobId == 301, "a killing blow after the fight is its own kill")
now = now + 1
xp = xp + 40
fire("PLAYER_XP_UPDATE")
ok(k3.xp == 40 and k3.killSeconds and k3.killSeconds > 0, "XP after combat ends still reaches its kill, which keeps its combat time")
now = now + 30
xp = xp + 10
fire("PLAYER_XP_UPDATE")
ok(killCount() == 3, "XP with no killing blow or XP line (exploration, gathering) is not taken for a kill")
-- A gray kill: a killing blow with no XP at all.
now = now + 5
fire("PLAYER_REGEN_DISABLED")
now = now + 6
fire("PARTY_KILL", "Player-1-0000ABCD", "Creature-0-1-2-3-299-0000A1")
ok(killCount() == 4 and last("kill").mobId == 299 and last("kill").xp == nil, "a gray kill with no XP is logged from the killing blow")
fire("PLAYER_REGEN_ENABLED")
-- Pet killing blows are logged with pet = true (and their XP line does not double-log); group XP lines are not taken.
petGuid = "Pet-0-1-2-3-4-0000B2"
now = now + 20
fire("PARTY_KILL", petGuid, "Creature-0-1-2-3-305-0000A5")
fire("CHAT_MSG_COMBAT_XP_GAIN", "Young Wolf dies, you gain 30 experience.")
ok(killCount() == 5 and last("kill").pet == true and last("kill").mobId == 305, "a pet's killing blow is logged with pet = true and its XP line does not double-log")
petGuid = nil
now = now + 20
fire("CHAT_MSG_COMBAT_XP_GAIN", "Young Wolf dies, you gain 30 experience. (+3 group bonus)")
ok(killCount() == 5, "a shared group kill line is not taken")
GetNumGroupMembers = function() return 3 end
now = now + 20
fire("CHAT_MSG_COMBAT_XP_GAIN", "Young Wolf dies, you gain 30 experience.")
ok(killCount() == 5, "in a group, an XP line alone is not taken for our kill")
GetNumGroupMembers = nil
now = now + 20
fire("PLAYER_REGEN_DISABLED")
now = now + 4
xp = xp + 30
fire("PLAYER_XP_UPDATE")
fire("CHAT_MSG_COMBAT_XP_GAIN", "Young Wolf dies, you gain 30 experience.")
ok(killCount() == 6 and last("kill").mobId == 305 and last("kill").xp == 30, "XP just before the XP line still belongs to that kill")
fire("PLAYER_REGEN_ENABLED")
ok(last("kill").uiMapId == 1429, "kills are stamped with the zone map")

dead = true
fire("PLAYER_DEAD")
now = now + 40
dead = false
fire("PLAYER_UNGHOST")
QM.Data.Own.zoneRanges = QM.Data.Own.zoneRanges or {}
QM.Data.Own.zoneRanges[1436] = { min = 17, max = 24, n = 9 }
uiMap = 9001
fire("ZONE_CHANGED_NEW_AREA")
ok(last("zone") == nil, "a sub-zone map inside the same zone is not a zone change")
uiMap = 1436
fire("ZONE_CHANGED_NEW_AREA")
fire("ZONE_CHANGED_NEW_AREA")
local z = last("zone")
ok(z and z.uiMapId == 1436 and z.zoneMin == 17 and z.zoneMax == 24, "zone entry carries the zone's level range")
ok(heard.MobKilled == 6 and heard.PlayerDied == 1 and heard.PlayerRevived == 1 and heard.ZoneEntered == 1, "kills, death, revive and one zone change announced")
ok(heard.XpGained == 5, "XP gains announced")

-- Rested pool, bag slots and a vendor visit.
pool = pool + 150
fire("UPDATE_EXHAUSTION")
ok(last("rested") == nil, "a small rested change is not logged")
pool = pool + 100
fire("UPDATE_EXHAUSTION")
ok(last("rested") and last("rested").pool == pool, "rested pool change logged")
freeSlots[1] = 9
fire("BAG_UPDATE_DELAYED")
ok(last("bag") == nil, "one slot is not logged")
freeSlots[1] = 7
fire("BAG_UPDATE_DELAYED")
ok(last("bag") and last("bag").freeSlots == 11, "bag slots change logged")
fire("MERCHANT_SHOW")
money, freeSlots[1] = money + 500, 10
fire("MERCHANT_CLOSED")
ok(last("vendor") and last("vendor").money == 500 and last("vendor").sold == 3, "vendor visit logged with money and slots freed")

-- Objective progress, timed from the accept, then from the last rise.
setLog(3)
local q2 = rows[2].objectives[1]
q2.type = "monster"
fire("QUEST_LOG_UPDATE")
advance(2)
ok(last("progress") == nil, "the first read is a baseline")
local acceptAt = G.lastAction[2]
q2.have = 4
fire("QUEST_LOG_UPDATE")
fire("QUEST_LOG_UPDATE")
advance(2)
local p1 = last("progress")
ok(p1 and p1.questId == 2 and p1.count == 2 and p1.need == 5 and p1.objType == "monster" and p1.objNo == 1, "progress entry with count and type")
ok(p1.seconds and math.abs(p1.seconds - (G.Now() - 2 + 1 - acceptAt)) < 1.5, "progress seconds since the accept")
ok(p1.uiMapId == 1436 and p1.class == "SHAMAN", "progress stamped with the zone map and the class")
q2.have = 3
fire("QUEST_LOG_UPDATE")
advance(2)
ok(last("progress") == p1, "a count that drops back is not progress")
now = now + 25
q2.have = 5
fire("QUEST_LOG_UPDATE")
advance(2)
ok(last("progress") ~= p1 and math.abs(last("progress").seconds - 28) < 1.5, "next progress timed from the last rise")

local revive
for _, e in ipairs(DB.playLog.events) do if e.type == "revive" then revive = e end end
ok(revive and revive.activeSeconds == 40, "revive logs the time spent dead")

-- Turn-ins: samples carry the new fields and a share above zero.
xp = xp + 400
fire("QUEST_TURNED_IN", 2, 400, 0)
fire("PLAYER_XP_UPDATE")
fire("QUEST_TURNED_IN", 3, 100, 0)
advance(1)
local samples = Q.store().samples
local s2, s3 = samples[#samples - 1], samples[#samples]
ok(s2.questID == 2 and s2.shareSeconds > 0 and s3.shareSeconds > 0, "turn-ins have share time above zero")
ok(s2.acceptedAt and s2.acceptPlay and s2.turnPlay and s2.turnPlay > s2.acceptPlay and s2.split == 2, "samples carry accept time and play clock")
ok(s2.acceptX == 0.40 and s2.turnX == 0.40 and s2.turnMap == 1436, "samples carry accept and turn-in positions")
local turn
for _, e in ipairs(DB.playLog.events) do if e.type == "turnin" and e.questId == 2 then turn = e end end
ok(turn and turn.activeSeconds == s2.shareSeconds and turn.xp == 400, "turn-in entry carries share time and XP")

-- Abandon: a removed quest that was not turned in.
fire("QUEST_REMOVED", 1)
advance(3)
ok(DB.playLog.abandoned["Knore-Forever"][1] == 1, "abandoned quest kept per character")
fire("QUEST_REMOVED", 2)
advance(3)
ok(#DB.playLog.abandoned["Knore-Forever"] == 1, "a turned-in quest is not counted as abandoned")

-- Positions, thinned.
local before = 0
for _, e in ipairs(DB.playLog.events) do if e.type == "pos" then before = before + 1 end end
advance(30)
local still = 0
for _, e in ipairs(DB.playLog.events) do if e.type == "pos" then still = still + 1 end end
mapX = 0.45
advance(6)
local moved = 0
for _, e in ipairs(DB.playLog.events) do if e.type == "pos" then moved = moved + 1 end end
ok(still <= before + 1 and moved == still + 1, "positions kept only when the player moves (" .. before .. "," .. still .. "," .. moved .. ")")

-- A single kill whose killing blow arrives after combat ended, with no earlier kill to time
-- from (the last kill is over two minutes old): its time runs from combat start, which is held for a few seconds after the fight.
now = now + 130
fire("PLAYER_REGEN_DISABLED")
now = now + 9
fire("PLAYER_REGEN_ENABLED")
now = now + 1
fire("PARTY_KILL", "Player-1-0000ABCD", "Creature-0-1-2-3-301-0000A3")
local late = last("kill")
ok(late.mobId == 301 and late.killSeconds == 10, "a kill logged after combat ends, with no earlier kill, is timed from combat start (" .. tostring(late.killSeconds) .. ")")

-- Every stored entry fits SessionEvent, and nothing raised.
local bad = 0
for _, e in ipairs(DB.playLog.events) do if not E.Check("SessionEvent", e) then bad = bad + 1 end end
ok(bad == 0, "every stored entry fits SessionEvent")
ok(QM.Data.Game.errors == 0, "no game edge errors (" .. tostring(QM.Data.Game.lastError) .. ")")
ok(Bus.errors == 0, "no bus handler errors (" .. tostring(Bus.lastError) .. ")")
ok(heard.TelemetryRecorded and heard.TelemetryRecorded >= 8, "every entry announced as TelemetryRecorded")

-- Recheck 5 / Tess B: QUEST_TURNED_IN clears lastKillAt and lastKillMap so the next kill does not chain across turn-in
now = now + 10
fire("PARTY_KILL", "Player-1-0000ABCD", "Creature-0-1-2-3-306-0000B1")
ok(G.lastKillAt ~= nil, "kill sets lastKillAt")
now = now + 5
fire("QUEST_TURNED_IN", 2, 200)
ok(G.lastKillAt == nil and G.lastKillMap == nil, "QUEST_TURNED_IN clears lastKillAt and lastKillMap")
now = now + 10
fire("PARTY_KILL", "Player-1-0000ABCD", "Creature-0-1-2-3-307-0000B2")
ok(last("kill").cycleSeconds == nil, "kill after QUEST_TURNED_IN does not record a chained cycleSeconds")

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
