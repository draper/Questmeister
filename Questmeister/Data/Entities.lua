-- Data/Entities.lua: the shared entity shapes every layer uses as event payloads.
-- Pure Lua 5.1, no game calls. Shapes are field specs:
--   "number", "string", "boolean", "table", "function", "any"   a Lua type
--   "Location"                                                  another shape
--   "{PathPoint}", "{string}"                                   a list of shapes or types
--   "A|B"                                                       either; a trailing "?" means optional
-- Every shape also takes requestId, ok and error. A payload with ok = false only needs an error code.
-- A shape marked open = true is a stub for now: its fields are not checked yet.
local _, QM = ...

local E = { shapes = {} }
QM.Entities = E

E.errors = {
    ["not-found"] = true, ["hidden"] = true, ["no-route"] = true, ["source-loading"] = true,
    ["dropped"] = true, ["bad-request"] = true, ["not-eligible"] = true,
}

local COMMON = { requestId = "any?", ok = "boolean?", error = "string?" }
local LUA_TYPES = { number = true, string = true, boolean = true, table = true, ["function"] = true }

local function oneOf(set)
    return function(v) return set[v] ~= nil end
end
local FACTION = oneOf({ A = 1, H = 1, AH = 1 })

local function fraction(v) return type(v) == "number" and v >= 0 and v <= 1 end
local function positiveInt(v) return type(v) == "number" and v > 0 and v % 1 == 0 end

local S = E.shapes

S.Location = {
    uiMapId = "number", x = "number", y = "number", areaId = "number?", frame = "string?",
    converted = "string?", phase = "any?", radius = "number?", world = "table?", source = "string?",
    rules = { x = fraction, y = fraction, frame = oneOf({ forever = 1, era = 1, unknown = 1 }) },
}
S.QuestRef = { questId = "number", rules = { questId = positiveInt } }
S.RouteRequest = { questId = "number", candidate = "number?", rules = { questId = positiveInt } }
S.Quest = {
    id = "number", name = "string", level = "number?", minLevel = "number?", maxLevel = "number?",
    uiMapId = "number?", areaId = "number?", sortId = "number?",
    races = "{string}?", classes = "{string}?", faction = "string?", tags = "table?",
    starters = "{string}?", finishers = "{string}?", objectives = "{Objective}?", baseXp = "number?",
    reputationReward = "table?", requiredSkill = "any?", requiredRep = "table?",
    requiredItems = "table?", requiredSpell = "number?", flags = "table?", objectivesText = "table?",
    sources = "{string}?",
    rules = { id = positiveInt, faction = FACTION },
}
S.Objective = {
    questId = "number", n = "number", logNo = "number?",
    type = "string", text = "string?", count = "number?", targetIds = "{string}?",
    faction = "number?", value = "number?", creditId = "number?", locations = "{Location}?",
    mobLevelMin = "number?", mobLevelMax = "number?", elite = "boolean?", spawnCount = "number?",
    itemId = "number?", itemSources = "number?", itemStarts = "number?",
    spawnSpacing = "number?", spawnSpacingMap = "number?", spawnRef = "table?", spawnSpacingYards = "number?",
    mobDrop = "boolean?", dungeon = "boolean?", mobLevelGuessed = "boolean?", targetName = "string?",
    rules = { type = oneOf({ monster = 1, object = 1, item = 1, reputation = 1, killcredit = 1, spell = 1, event = 1, talk = 1, explore = 1, other = 1 }) },
}
S.Actor = {
    id = "string", type = "string", num = "number", name = "string?", friendlyTo = "string?",
    spawns = "{Location}?", paths = "table?", sources = "{string}?", verified = "boolean?",
    rules = { type = oneOf({ npc = 1, obj = 1, item = 1 }), friendlyTo = FACTION },
}
S.QuestState = {
    id = "number", title = "string?", level = "number?", zone = "string?", logSlot = "number?",
    isElite = "boolean?", suggestedGroup = "number?", inLog = "boolean", complete = "boolean?",
    failed = "boolean?", progress = "table?",
}
S.QuestData = { quests = "{Quest}", actors = "{Actor}?" }    -- QuestLoaded: quests plus their actors
S.QuestLog = { states = "{QuestState}" }
S.Player = {
    key = "string", faction = "string", race = "string?", class = "string?", level = "number",
    xp = "number?", xpMax = "number?", pos = "Location?", facing = "number?", inCombat = "boolean?",
    flying = "boolean?", moving = "boolean?", now = "number?", flightDest = "string?",
    knownTaxi = "table?", taxiSpots = "table?", reputation = "table?", skills = "table?",
    completed = "table?",
    rules = { faction = oneOf({ A = 1, H = 1 }) },
}
S.PathPoint = {
    uiMapId = "number", x = "number", y = "number", type = "string", label = "string?", arrow = "number?",
    rules = { x = fraction, y = fraction,
              type = oneOf({ start = 1, road = 1, straight = 1, flight = 1, boat = 1, stop = 1, ["end"] = 1 }) },
}
S.QuestRow = {
    questId = "number", title = "string", level = "number?", lane = "string?", text = "string?",
    xpPerMin = "number?", rank = "number?", colour = "string?", location = "Location?",
    rules = { lane = oneOf({ pickup = 1, questing = 1, turnin = 1 }) },
}
S.Route = {
    questId = "number", mode = "string", points = "{PathPoint}", aim = "PathPoint?",
    yards = "number?", minutes = "number?", flagged = "boolean?", step = "table?", row = "QuestRow?",
    rules = { mode = oneOf({ straight = 1, roads = 1, flight = 1 }) },
}
S.Candidate = { n = "number", label = "string", points = "{PathPoint}", location = "Location", yards = "number?" }
S.CandidateList = { questId = "number", candidates = "{Candidate}", row = "QuestRow?" }
S.Setting = { key = "string", value = "any" }
S.HiddenList = { questIds = "{number}" }
S.Result = {}                                               -- a result with only ok, error, requestId

-- Optimizer Data tier: quest facts, player state, guide favor, execution-speed rates, play log.
S.Spot = {
    uiMapId = "number?", areaId = "number?", x = "number?", y = "number?", actor = "string?", name = "string?",
    world = "table?",
    rules = { x = fraction, y = fraction },
}
S.QuestFacts = {
    questId = "number", name = "string?", level = "number?", requiredLevel = "number?", xp = "number?",
    objectives = "{Objective}", giver = "Spot?", turnIn = "Spot?", prereqsAll = "{number}?",
    prereqsAny = "{number}?", unlocks = "{number}?", exclusive = "{number}?", tag = "string?",
    specialFlags = "number?", sourceItemId = "number?", requiredSourceItems = "{number}?", objectiveLines = "string?",
    dungeon = "{Spot}?", raceMask = "number?", classMask = "number?", faction = "string?",
    questZone = "number?", available = "string?", levelBand = "number?", source = "string?",
    races = "{string}?", classes = "{string}?", itemStarted = "boolean?",
    rules = { questId = positiveInt, tag = oneOf({ elite = 1, dungeon = 1, raid = 1 }), faction = FACTION },
}
S.AuditStore = { chars = "table" }
S.QuestFactsQuery = { questIds = "{number}" }
-- A quest in reach: routing's minutes from the player to its giver, today's score and rank.
S.QuestCandidate = {
    questId = "number", minutes = "number?", how = "string?", inLog = "boolean?", score = "number?",
    rank = "number?", uiMapId = "number?", zone = "string?", current = "boolean?",
    rules = { questId = positiveInt },
}
S.QuestCandidateQuery = { max = "number?" }
S.QuestCandidateList = { candidates = "{QuestCandidate}", uiMapId = "number?" }
S.QuestFactsList = { facts = "{QuestFacts}", missing = "{number}?" }
S.Hearth = { home = "string?", cooldown = "number" }
S.PlayerState = {
    key = "string", level = "number", xp = "number?", xpMax = "number?", position = "Spot?", zone = "string?",
    questLog = "{QuestState}", completed = "table", abandoned = "{number}", rested = "number",
    freeBagSlots = "number?", bagItems = "table?", hearth = "Hearth?", talents = "string?", at = "number?", target = "TargetInfo?",
}
S.TargetInfo = { mobId = "number?", level = "number?", rank = "string?", dead = "boolean?" }
S.TravelLeg = {
    from = "string?", to = "string?", uiMapId = "number?", modelMinutes = "number", actualMinutes = "number",
    rules = { modelMinutes = function(v) return v > 0 end, actualMinutes = function(v) return v >= 0 end },
}
local function levelBand(v)
    local lo, hi = string.match(v, "^(%d+)%-(%d+)$")
    return lo ~= nil and tonumber(lo) <= tonumber(hi)
end
S.GuideFavor = {
    questId = "number", levelBand = "string", favor = "string",
    rules = { questId = positiveInt, levelBand = levelBand, favor = oneOf({ both = 1, one = 1, skipped = 1, absent = 1, none = 1 }) },
}
S.GuideFavorQuery = { questIds = "{number}?", level = "number?" }
S.GuideFavorList = { rows = "{GuideFavor}", source = "string?" }
S.RateCell = { key = "string", n = "number", mean = "number", m2 = "number", count = "number?", hours = "number?" }
S.RateEstimate = {
    key = "string", model = "number", measured = "number?", n = "number", factor = "number", value = "number",
    rules = { factor = function(v) return v >= 0.7 and v <= 1.5 end },
}
S.RateQuery = { keys = "{string}?", models = "table?" }
S.RateTable = { cells = "{RateCell}", estimates = "{RateEstimate}?" }
S.SessionEvent = {
    t = "number", type = "string", char = "string?", level = "number?", uiMapId = "number?",
    x = "number?", y = "number?", zone = "string?", questId = "number?", xp = "number?",
    mobId = "number?", mobLevel = "number?", rank = "string?", activeSeconds = "number?",
    acceptedAt = "number?", objType = "string?", objCount = "number?",
    -- stamps on every entry but positions
    talents = "string?", version = "string?", db = "string?", freeSlots = "number?",
    -- kill: rested part of its XP, combat slice and full kill cycle (including recovery)
    rested = "number?", killSeconds = "number?", cycleSeconds = "number?", pet = "boolean?",
    spawnSpacingYards = "number?",
    -- trip / recording fields: logged-in time since accept, movement form, other XP, plan picks
    loggedInSeconds = "number?", form = "string?", source = "string?", amount = "number?",
    pick = "{number}?", items = "{number}?", mobXp = "number?", minutes = "number?",
    travelMin = "number?", objMin = "number?", stopsMin = "number?", riskMin = "number?", baseline = "number?",
    -- progress: objective number, how many more, seconds since the quest's last action
    objNo = "number?", count = "number?", need = "number?", seconds = "number?",
    class = "string?",
    -- login: XP, rested pool, quest log with progress, completed count; reload or a fresh login
    xpNow = "number?", xpMax = "number?", pool = "number?", quests = "table?", completedCount = "number?",
    session = "string?",
    -- vendor: money from sales; leg: routing's minutes against real ones
    money = "number?", sold = "number?", legFrom = "string?", legTo = "string?", legMin = "number?", legActual = "number?",
    -- zone: the level range of the zone's quests
    zoneMin = "number?", zoneMax = "number?",
    -- stall (logged by Logic later)
    rule = "string?", cause = "string?",
    rules = {
        x = fraction, y = fraction,
        type = oneOf({ accept = 1, progress = 1, complete = 1, turnin = 1, abandon = 1, kill = 1, death = 1, revive = 1,
                       zone = 1, level = 1, bag = 1, vendor = 1, rested = 1, pos = 1, leg = 1, stall = 1,
                       login = 1, logout = 1, plan = 1, xp = 1, loot = 1 }),
        session = oneOf({ login = 1, reload = 1 }),
    },
}
S.XpGain = {
    amount = "number", source = "string", level = "number", questId = "number?", mobId = "number?", rested = "number?",
    mobLevel = "number?", rank = "string?", uiMapId = "number?",
    rules = { source = oneOf({ kill = 1, quest = 1, explore = 1, discovery = 1, other = 1 }) },
}

S.PlanTelemetry = {
    pick = "{number}?", xp = "number?", mobXp = "number?", minutes = "number?",
    travelMin = "number?", objMin = "number?", stopsMin = "number?", riskMin = "number?",
    baseline = "number?",
}

-- Stubs, filled in by later phases.
for _, name in ipairs({ "View", "Command", "QuestList", "QuestDetail", "TurnIn", "TurnInList", "Notice",
                        "Dialog", "RoadQuery", "Roads", "RoadNode", "RoadEdge", "SettingList", "SavedState",
                        "HistorySample", "SourceStatus", "Relation", "Chain", "Item", "Zone", "GuideStep" }) do
    S[name] = { open = true }
end

local check

-- Checks one value against one spec; returns true, or false and a message.
local function checkSpec(spec, v, path)
    local optional = spec:sub(-1) == "?"
    if optional then spec = spec:sub(1, -2) end
    if v == nil then
        if optional then return true end
        return false, path .. ": missing"
    end
    local lastErr
    for alt in spec:gmatch("[^|]+") do
        local good, err
        local item = alt:match("^{(.+)}$")
        if item then
            if type(v) ~= "table" then
                good, err = false, path .. ": expected a list of " .. item
            else
                good = true
                for i, x in ipairs(v) do
                    good, err = checkSpec(item, x, path .. "[" .. i .. "]")
                    if not good then break end
                end
            end
        elseif alt == "any" then
            good = true
        elseif LUA_TYPES[alt] then
            good = type(v) == alt
            if not good then err = path .. ": expected " .. alt .. ", got " .. type(v) end
        elseif S[alt] then
            good, err = check(alt, v, path)
        else
            error("Entities: unknown spec " .. alt)
        end
        if good then return true end
        lastErr = err
    end
    return false, lastErr
end

-- Checks t against shape name ("Route", or "CandidateList|Route" for either); returns true,
-- or false and a message naming the field.
check = function(name, t, path)
    path = path or name
    if name:match("|") then return checkSpec(name, t, path) end
    local shape = S[name]
    if not shape then error("Entities: unknown shape " .. tostring(name), 2) end
    if type(t) ~= "table" then return false, path .. ": expected a table" end
    for field, spec in pairs(COMMON) do
        local good, err = checkSpec(spec, t[field], path .. "." .. field)
        if not good then return false, err end
    end
    if t.error ~= nil and not E.errors[t.error] then return false, path .. ".error: unknown code " .. tostring(t.error) end
    if t.ok == false then
        if t.error == nil then return false, path .. ".error: missing on a failed result" end
        return true
    end
    if shape.open then return true end
    for field, spec in pairs(shape) do
        if field ~= "rules" then
            local good, err = checkSpec(spec, t[field], path .. "." .. field)
            if not good then return false, err end
        end
    end
    for field in pairs(t) do
        if shape[field] == nil and COMMON[field] == nil then return false, path .. "." .. tostring(field) .. ": not in the shape" end
    end
    for field, rule in pairs(shape.rules or {}) do
        if t[field] ~= nil and not rule(t[field]) then return false, path .. "." .. field .. ": bad value " .. tostring(t[field]) end
    end
    return true
end
E.Check = check

-- Returns t when it fits the shape, or raises with the message.
function E.New(name, t)
    local good, err = check(name, t)
    if not good then error(err, 2) end
    return t
end

-- A failed result: { ok = false, error = code } plus any extra fields.
function E.Fail(code, extra)
    assert(E.errors[code], "unknown error code " .. tostring(code))
    local t = { ok = false, error = code }
    for k, v in pairs(extra or {}) do t[k] = v end
    return t
end

function E.QuestRef(questId, requestId)
    return E.New("QuestRef", { questId = questId, requestId = requestId })
end

-- A plottable point at a Location.
function E.PathPoint(loc, pointType, label, arrow)
    return E.New("PathPoint", { uiMapId = loc.uiMapId, x = loc.x, y = loc.y, type = pointType, label = label, arrow = arrow })
end
