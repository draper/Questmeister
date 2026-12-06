-- Questmeister 0.1.0 (SavedVariables: QUESTMEISTER_DB)
-- Quest optimizer for WoW Forever, split out of Grokbot Connect 0.6.10 on Dec 4 2026.
-- Ranks quests (XP per minute, travel and zone proximity, route clustering, trip value),
-- shows them in the Three Lanes panel (Pick Up, Questing, Turn In), and lets the player
-- pick a route. Questie is read-only. Shortest Path Forever does all routing and is optional.
-- Grokbot Connect is optional: when it is loaded, Questmeister reads two values from its
-- read-only GrokbotConnect.Telemetry table (see README). Nothing here writes to EDDRAPER_DB.

local ADDON_NAME, QM = ...
if type(QM) ~= "table" then
    QM = {}
end

-- Read ## Version from the TOC at runtime (same method as Grokbot Connect 0.6.8+).
local function tocVersion()
    local value
    local meta = C_AddOns
    if type(meta) == "table" and type(meta.GetAddOnMetadata) == "function" then
        local ok, result = pcall(meta.GetAddOnMetadata, ADDON_NAME, "Version")
        if ok then
            value = result
        end
    end
    if (type(value) ~= "string" or value == "") and type(GetAddOnMetadata) == "function" then
        local ok, result = pcall(GetAddOnMetadata, ADDON_NAME, "Version")
        if ok then
            value = result
        end
    end
    if type(value) == "string" and value ~= "" then
        return value
    end
    return "0.1.0"
end

QUESTMEISTER_DB = QUESTMEISTER_DB or {}

-- Labels for the game's key-assignment menu. The XML file in this folder (auto-loaded,
-- not listed in the TOC) puts the entry under its own Questmeister category.
BINDING_HEADER_QUESTMEISTER = "Questmeister"
BINDING_NAME_QUESTMEISTER_QUESTS = "Toggle Quests (Three Lanes)"

-- Public table. Other addons may read it; see README "Interfaces".
Questmeister = Questmeister or {}
Questmeister.API_VERSION = 1
Questmeister.Version = tocVersion

local DEFAULTS = {
    verbose = false, -- /questmeister verbose
}

-- Not a snapshot toggle. When on, Questmeister.RouteTo may call
-- ShortestPathForever.API.Navigate / NavigateRoute. Default off.
local INTEGRATION_DEFAULTS = {
    shortestPathIntegration = false,
    includeDungeonQuests = false, -- opt-in; dungeon and raid quests on the pick list
}

-- Zone-grouped quest log only. Elites stay hidden until this is turned on.
local QUESTLOG_DEFAULTS = {
    showEliteQuests = false,
}

-- Navigation, turn-ins, strip, minimap and the route picker.
-- Only these settings persist; trips, selections and strip checks are session-only.
local NAV = {
    DEFAULTS = {
        navMergedTrip = true,       -- quest log clicks build one merged trip (when the picker is off)
        navAutoAfterAccept = true,  -- Q-5: route to a new quest's first objective (never while the picker is on)
        navNewPickupFirst = false,  -- open question default: a new quest joins (appends to) an active trip
        navAutoComplete = true,     -- T-8: auto turn-in after the player opens the NPC dialog
        navReadout = true,          -- T-11: trip readout while navigating
        navAutoPick = true,         -- strip: checks follow the best set until edited
        navTwoLevels = false,       -- strip: target two levels (next cap estimated)
        navPollSeconds = 30,        -- T-10: log re-check interval
        navClusterYards = 15,       -- T-6: turn-ins within this radius are one stop
        minimapHide = false,
        minimapAngle = 225,
        pickerMode = true,          -- Ed's picker model (Dec 4 2026): a click draws candidate routes, the player picks one
        pickerRoutes = 3,           -- most candidates drawn at once (open decision for Ed; 1 to 5)
        pickerAutoBest = true,      -- Dec 5 2026: with several routes, route 1 (the best) starts at once; click another to switch
        pickerAutoOne = true,       -- Dec 5 2026: a click with exactly one known route starts it (nothing to choose)
        navOwn = true,              -- Dec 5 2026: Questmeister guides picked routes itself (Guide.lua); off hands picks to Shortest Path Forever
        navLiveArrow = true,        -- live arrow under the route bar; uses the guide's ticker (Ed, Dec 5: on by default)
        navBarAt = "panel",         -- Dec 5 2026: where the route bar sits: panel | minimap | top (NavBar.lua)
        navRoads = true,            -- 0.2.2: follow the road graph (RoadData.lua) where a zone has one
        navFlights = true,          -- Dec 5 2026: another zone: go to the nearest flight master and fly (Flight.lua)
        navPopup = true,            -- Dec 5 2026: next-step popup beside the clicked row, strip row or pin (Popup.lua)
        navMinimap = true,          -- route dots, diamond and edge marker on the minimap; same ticker, on by default
        navDotPulse = false,        -- dots-only pulse along the picked route; needs a 0.14 s timer, off until Ed rules on timers
        lanesGlass = false,         -- 0.2.4: optional 73% fill on Three Lanes; solid is the default
        lodestar = true,            -- 0.2.5: minimized three-lane flow under the minimap
        lodestarRows = 3,           -- 0.2.5: tracked rows shown (1 to 4)
        mainShown = false,          -- 0.2.5.7: main list starts hidden; written on toggle, not restored at login
        routeBar = false,            -- 0.2.5.8: thin route bar off; Lodestar already shows the next step
    },
}

local INTEGRATION_LABELS = {
    { key = "shortestPathIntegration", label = "Shortest Path Forever integration" },
    { key = "includeDungeonQuests", label = "Include dungeon and raid quests" },
}

local function db()
    if type(QUESTMEISTER_DB) ~= "table" then
        QUESTMEISTER_DB = {}
    end
    if type(QUESTMEISTER_DB.settings) ~= "table" then
        QUESTMEISTER_DB.settings = {}
    end
    local s = QUESTMEISTER_DB.settings
    -- One time (Dec 5 2026): the live arrow was saved as off before Ed allowed the timer. Turn it on
    -- once; after this his own choice stands.
    if s.navLiveMigrated == nil then
        s.navLiveMigrated = true
        s.navLiveArrow = true
    end
    -- One time (Dec 5 2026): the route bar used to sit at the top of the screen. Move it to the panel; any
    -- saved top position (navBarPoint, navBarX, navBarY, none are written today) is dropped.
    if s.navBarMigrated == nil then
        s.navBarMigrated = true
        s.navBarAt = "panel"
        s.navBarPoint, s.navBarX, s.navBarY = nil, nil, nil
    end
    if s.verbose == nil then
        s.verbose = DEFAULTS.verbose
    end
    for _, defaults in ipairs({ INTEGRATION_DEFAULTS, QUESTLOG_DEFAULTS, NAV.DEFAULTS }) do
        for key, default in pairs(defaults) do
            if s[key] == nil then
                s[key] = default
            end
        end
    end
    return QUESTMEISTER_DB
end

local function log(msg)
    if db().settings.verbose then
        print("|cff88ccffQuestmeister|r " .. msg)
    end
end

local function settingOn(key, default)
    local v = db().settings[key]
    if v == nil then
        return default and true or false
    end
    return v and true or false
end

-- Copied unchanged from Grokbot Connect 0.6.10 (no runtime dependency on it).
-- Forever can mark some values secret (combat, instances). Those cannot be
-- compared, concatenated, or stored. Skip them instead of erroring.
local function public(v)
    if v == nil then
        return nil
    end
    if issecretvalue and issecretvalue(v) then
        return nil
    end
    return v
end

local function characterKey()
    local name = public(UnitName("player"))
    local realm = public(GetRealmName())
    if not name or not realm then
        return nil
    end
    return name .. "-" .. realm
end

local function pcallVal(fn, ...)
    local results = { pcall(fn, ...) }
    if not results[1] then
        return nil
    end
    return unpack(results, 2, #results)
end

local function captureQuestLog()
    local quests = {}
    local n = pcallVal(C_QuestLog.GetNumQuestLogEntries) or 0
    for i = 1, n do
        local info = pcallVal(C_QuestLog.GetInfo, i)
        if info and not info.isHeader and info.questID and info.questID > 0 then
            local objectives = {}
            local objs = pcallVal(C_QuestLog.GetQuestObjectives, info.questID)
            if type(objs) == "table" then
                for _, o in ipairs(objs) do
                    objectives[#objectives + 1] = {
                        text = public(o.text),
                        type = public(o.type),
                        finished = public(o.finished),
                        fulfilled = public(o.numFulfilled),
                        required = public(o.numRequired),
                    }
                end
            end
            local complete = pcallVal(C_QuestLog.IsComplete, info.questID)
            quests[#quests + 1] = {
                questID = public(info.questID),
                title = public(info.title),
                level = public(info.level),
                isComplete = public(complete),
                objectives = objectives,
            }
        end
    end
    return quests
end

local function currentZoneName()
    return public(GetZoneText()) or "Unknown"
end

-- Read-only view of Grokbot Connect telemetry, when that addon is loaded.
-- GrokbotConnect.Telemetry is documented in both READMEs. Missing addon or
-- missing function: nil, never an error.
local function telemetry()
    local g = rawget(_G, "GrokbotConnect")
    local t = type(g) == "table" and g.Telemetry
    if type(t) == "table" then
        return t
    end
    return nil
end

local function telemetrySnapshot(key)
    local t = telemetry()
    if t and type(t.Snapshot) == "function" then
        local snap = pcallVal(t.Snapshot, key)
        if type(snap) == "table" then
            return snap
        end
    end
    return nil
end

local function telemetryLastCapturedAt()
    local t = telemetry()
    if t and type(t.LastCapturedAt) == "function" then
        return pcallVal(t.LastCapturedAt)
    end
    return nil
end

-- One-time, non-destructive copy of optimizer settings out of Grokbot Connect's
-- EDDRAPER_DB (0.6.10 and earlier kept them there). EDDRAPER_DB is only read.
-- zoneFeed is not copied: the Zone Feed is the mandatory baseline and starts on.
local MIGRATE_SETTINGS = {
    "shortestPathIntegration", "includeDungeonQuests", "showEliteQuests",
    "navMergedTrip", "navAutoAfterAccept", "navNewPickupFirst", "navAutoComplete",
    "navReadout", "navAutoPick", "navTwoLevels", "navPollSeconds", "navClusterYards",
    "minimapHide", "minimapAngle", "minimapLDB", "zoneFeedGoal", "zoneFeedGoalFaction",
}
local MIGRATE_TOP = { "questPickList", "questTimes" }

local function deepCopy(v, seen)
    if type(v) ~= "table" then
        return v
    end
    seen = seen or {}
    if seen[v] then
        return seen[v]
    end
    local t = {}
    seen[v] = t
    for k, x in pairs(v) do
        t[deepCopy(k, seen)] = deepCopy(x, seen)
    end
    return t
end

local function migrateFromGrokbotConnect()
    local d = db()
    if d.migratedFromGrokbotConnect then
        return false
    end
    local src = rawget(_G, "EDDRAPER_DB")
    if type(src) ~= "table" then
        return false -- Grokbot Connect not installed (or not loaded yet); try again next login
    end
    local copied = 0
    local ss = type(src.settings) == "table" and src.settings or {}
    for _, key in ipairs(MIGRATE_SETTINGS) do
        if ss[key] ~= nil then
            d.settings[key] = deepCopy(ss[key])
            copied = copied + 1
        end
    end
    for _, key in ipairs(MIGRATE_TOP) do
        if src[key] ~= nil and d[key] == nil then
            d[key] = deepCopy(src[key])
            copied = copied + 1
        end
    end
    d.migratedFromGrokbotConnect = { at = time and time() or 0, copied = copied, from = "EDDRAPER_DB" }
    return true, copied
end

-- Suppressed quests (0.2.6.1). Per character, keyed by questID, kept in
-- QUESTMEISTER_DB.suppressed[Name-Realm][questID] = title. One character's
-- "too hard" is not another's. The only way back is the Rescan button on Three Lanes,
-- which clears this character's whole set. Reads skip db() so row loops stay cheap.
local SUPPRESS = {}
local suppressKeyCache

local function suppressKey()
    if suppressKeyCache then
        return suppressKeyCache
    end
    local k = characterKey()
    if k then
        suppressKeyCache = k
        return k
    end
    return "unknown"
end

local function suppressSet(create)
    local d = QUESTMEISTER_DB
    if type(d) ~= "table" then
        if not create then
            return nil
        end
        d = db()
    end
    if type(d.suppressed) ~= "table" then
        if not create then
            return nil
        end
        d.suppressed = {}
    end
    local key = suppressKey()
    local set = d.suppressed[key]
    if type(set) ~= "table" then
        if not create then
            return nil
        end
        set = {}
        d.suppressed[key] = set
    end
    return set
end

function SUPPRESS.is(qid)
    qid = tonumber(qid)
    if not qid then
        return false
    end
    local set = suppressSet(false)
    return set ~= nil and set[qid] ~= nil
end

function SUPPRESS.add(qid, title)
    qid = tonumber(qid)
    if not qid then
        return false
    end
    suppressSet(true)[qid] = (type(title) == "string" and title ~= "") and title or true
    return true
end

function SUPPRESS.count()
    local set = suppressSet(false)
    local n = 0
    if set then
        for _ in pairs(set) do
            n = n + 1
        end
    end
    return n
end

-- Clear every suppressed quest for this character. Returns how many came back.
function SUPPRESS.clear()
    local n = SUPPRESS.count()
    local d = QUESTMEISTER_DB
    if n > 0 and type(d) == "table" and type(d.suppressed) == "table" then
        d.suppressed[suppressKey()] = nil
    end
    return n
end

-- Keep only the recs whose questID is not suppressed. Returns the same table when
-- nothing is suppressed, so cached lists are never copied needlessly.
function SUPPRESS.filter(list, getID)
    if type(list) ~= "table" or SUPPRESS.count() == 0 then
        return list
    end
    local out = {}
    for _, rec in ipairs(list) do
        local qid = getID and getID(rec) or (type(rec) == "table" and (rec.questID or rec.id))
        if not SUPPRESS.is(qid) then
            out[#out + 1] = rec
        end
    end
    return out
end

-- Shared with the files after this one in the TOC (split plumbing, not an API).
QM.ADDON_NAME = ADDON_NAME
QM.INTEGRATION_DEFAULTS = INTEGRATION_DEFAULTS
QM.INTEGRATION_LABELS = INTEGRATION_LABELS
QM.NAV = NAV
QM.SUPPRESS = SUPPRESS
QM.QUESTLOG_DEFAULTS = QUESTLOG_DEFAULTS
QM.captureQuestLog = captureQuestLog
QM.characterKey = characterKey
QM.currentZoneName = currentZoneName
QM.db = db
QM.log = log
QM.migrateFromGrokbotConnect = migrateFromGrokbotConnect
QM.pcallVal = pcallVal
QM.public = public
QM.settingOn = settingOn
QM.telemetryLastCapturedAt = telemetryLastCapturedAt
QM.telemetrySnapshot = telemetrySnapshot
