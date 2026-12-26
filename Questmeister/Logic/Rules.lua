-- Logic/Rules.lua: the hard rules applied before any scoring (OPTIMIZER.md 6.1). Pure Lua 5.1.
-- A quest that breaks a rule is left out with the rule's name; nothing here judges a quest's value.
-- Prerequisites come from game data only (the completed set and the quest log).
local _, QM = ...
local Logic = QM.Logic or {}
QM.Logic = Logic

local Rules = {}
Logic.Rules = Rules

-- OptimizerRules (start values; dungeons, elites, farming, flights and deaths stay the player's calls).
Rules.defaults = {
    dungeons = false, pvp = false, groupElites = false, soloEliteMax = 0, mobFarming = true, flights = true,
    hearth = true, maxDeathsPerHour = 1, grayCutoff = 5, horizonMin = 60, trainerTrips = false,
}

function Rules.Merge(over)
    local out = {}
    for k, v in pairs(Rules.defaults) do out[k] = v end
    for k, v in pairs(type(over) == "table" and over or {}) do
        if Rules.defaults[k] ~= nil and type(v) == type(Rules.defaults[k]) then out[k] = v end
    end
    return out
end

local function anyIn(list, set)
    for _, id in ipairs(list or {}) do
        if set[id] then return true end
    end
    return false
end

local function allIn(list, set)
    for _, id in ipairs(list or {}) do
        if not set[id] then return false end
    end
    return true
end

-- True when the quest is a dungeon or raid quest.
function Rules.IsDungeon(f)
    return f.tag == "dungeon" or f.tag == "raid" or (type(f.dungeon) == "table" and #f.dungeon > 0)
end

-- The highest elite target level among the quest's objectives, or nil when it has none.
function Rules.EliteLevel(f)
    local top
    for _, o in ipairs(f.objectives or {}) do
        if o.elite then top = math.max(top or 0, o.mobLevelMax or o.mobLevelMin or 99) end
    end
    if f.tag == "elite" and not top then top = f.level or 99 end
    return top
end

-- Checks one QuestFacts against the rules. state = { level, completed = set, inLog = set,
-- hidden = set? }. Returns true, or false and the rule: completed, level, dungeon, elite, gray,
-- hidden, unavailable, prereq, exclusive, materials, item. Danger (deaths per hour) is checked after the estimate.
function Rules.Check(f, state, rules)
    rules = rules or Rules.defaults
    local id = f.questId
    local inLog = state.inLog and state.inLog[id]
    if state.hidden and state.hidden[id] then return false, "hidden" end
    if not inLog and state.completed and state.completed[id] then return false, "completed" end
    if not inLog and (f.requiredLevel or 1) > (state.level or 1) then return false, "level" end
    if not inLog and f.available == "no" then return false, "unavailable" end
    if Rules.IsDungeon(f) and not rules.dungeons then return false, "dungeon" end
    if not inLog and f.tag == "pvp" and not rules.pvp then return false, "pvp" end
    local elite = Rules.EliteLevel(f)
    if elite and not rules.groupElites and elite > (rules.soloEliteMax or 0) then return false, "elite" end
    if f.level and (state.level or 1) - f.level > rules.grayCutoff then return false, "gray" end
    if not inLog then
        local done = state.completed or {}
        if f.prereqsAll and not allIn(f.prereqsAll, done) then return false, "prereq" end
        if f.prereqsAny and not anyIn(f.prereqsAny, done) then return false, "prereq" end
        if f.exclusive and (anyIn(f.exclusive, done) or anyIn(f.exclusive, state.inLog or {})) then
            return false, "exclusive"
        end
    end
    if Rules.NeedsMaterials(f, state) then return false, "materials" end
    -- Item-started quests are not Pick Up candidates until the starter item is in the bags.
    if not inLog and f.itemStarted then
        local itemId = f.sourceItemId
        local bags = state.bags or {}
        if not itemId or (bags[itemId] or 0) <= 0 then return false, "item" end
    end
    return true
end

local function actorId(spot)
    return spot and type(spot.actor) == "string" and tonumber(spot.actor:match("^npc:(%d+)")) or nil
end

local function provided(f, itemId)
    if not itemId then return false end
    if f.sourceItemId == itemId then return true end
    for _, id in ipairs(f.requiredSourceItems or {}) do if id == itemId then return true end end
    return false
end

-- True when the quest needs gathered or crafted materials, or items that do not come from its own
-- objectives, and they are not in the bags. Such a quest is left out rather than priced as if the
-- materials were free. state.bags = { [itemId] = count }.
Rules.MATERIAL_WORDS = { "stocked", "shipment", "writ", "bundle" }
function Rules.NeedsMaterials(f, state)
    state = state or {}
    local bags = state.bags or {}
    for _, o in ipairs(f.objectives or {}) do
        if o.type == "item" and o.itemId and o.itemSources == 0 and not provided(f, o.itemId)
           and o.itemStarts ~= f.questId then
            local need = o.count or 1
            if (bags[o.itemId] or 0) < math.max(need, 1) then return true end
        end
    end
    -- A delivery to the quest giver or turn-in NPC, stored as a monster objective on that NPC,
    -- whose text asks for stocked crates, shipments or writs: the goods are gathered or crafted.
    local g, t = actorId(f.giver), actorId(f.turnIn)
    local text = string.lower(f.objectiveLines or "")
    for _, o in ipairs(f.objectives or {}) do
        if o.type == "monster" then
            for _, tid in ipairs(o.targetIds or {}) do
                local n = tonumber(tostring(tid):match("^npc:(%d+)"))
                if n and (n == g or n == t) then
                    for _, w in ipairs(Rules.MATERIAL_WORDS) do
                        if text:find(w, 1, true) then return true end
                    end
                end
            end
        end
    end
    return false
end

-- The deaths-per-hour ceiling, applied to an estimate's predicted rate.
function Rules.Danger(deathsPerHour, rules)
    rules = rules or Rules.defaults
    return (deathsPerHour or 0) > rules.maxDeathsPerHour
end
