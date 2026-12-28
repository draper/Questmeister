-- Data/Sources/Own.lua: Tier 1 quest adapter over our generated tables (QM.Data.Gen).
-- Pure Lua 5.1, no game calls. Sole quest facts source for Questmeister.
local _, QM = ...
QM.Data = QM.Data or {}

local Own = { cache = {}, diffs = {}, zoneRanges = {} }
QM.Data.Own = Own

local function gen()
    return QM.Data and QM.Data.Gen
end

function Own.HasData()
    local g = gen()
    return type(g) == "table" and type(g.ByQuest) == "table" and type(g.Zones) == "table"
end

function Own.Reset()
    Own.cache = {}
    Own.diffs = {}
    Own.zoneRanges = {}
end

-- Splits a pipe-delimited row without touching string matching edge cases on empty fields.
local function splitRow(s)
    local out, start, len = {}, 1, #s
    local i = 1
    while i <= len do
        if s:sub(i, i) == "|" then
            out[#out + 1] = s:sub(start, i - 1)
            start = i + 1
        end
        i = i + 1
    end
    out[#out + 1] = s:sub(start)
    return out
end

local function str(v)
    if v == nil or v == "" then return nil end
    return v
end

local function strList(v)
    if v == nil or v == "" then return nil end
    local out = {}
    for item in v:gmatch("[^,]+") do out[#out + 1] = item end
    return #out > 0 and out or nil
end

local function idList(v)
    if v == nil or v == "" then return nil end
    local out = {}
    for item in v:gmatch("[^,]+") do
        local n = tonumber(item)
        if n then out[#out + 1] = n end
    end
    return #out > 0 and out or nil
end

local function num(v)
    if v == nil or v == "" then return nil end
    return tonumber(v)
end

local function frac(pct)
    local n = tonumber(pct)
    if not n then return nil end
    n = n / 100
    if n < 0 then n = 0 elseif n > 1 then n = 1 end
    return n
end

local function decodeSpot(raw, npcId, fallbackMap)
    local m, x, y
    if type(raw) == "string" and raw ~= "" then
        local ms, xs, ys = raw:match("^(%d+):([%d%.]+):([%d%.]+)$")
        m, x, y = tonumber(ms), frac(xs), frac(ys)
    end
    local actor = npcId and ("npc:" .. tostring(npcId)) or nil
    if not m and not actor then return nil end
    return {
        actor = actor,
        uiMapId = m or fallbackMap,
        x = (m and x) or nil,
        y = (m and y) or nil,
    }
end

local function decodeObjectives(questId, raw, objText)
    local list = {}
    if type(raw) == "string" and raw ~= "" then
        for item in raw:gmatch("[^;]+") do
            local ns, ms, xs, ys = item:match("^(%d+)@(%d+):([%d%.]+):([%d%.]+)$")
            local n, m, x, y = tonumber(ns), tonumber(ms), frac(xs), frac(ys)
            if n and m and x and y then
                list[#list + 1] = {
                    questId = questId,
                    n = n,
                    type = "other",
                    locations = { { uiMapId = m, x = x, y = y } },
                }
            end
        end
    end
    if type(objText) == "string" and objText ~= "" then
        if #list > 0 then
            list[1].text = objText
        else
            list[1] = {
                questId = questId,
                n = 1,
                type = "other",
                text = objText,
                locations = {},
            }
        end
    end
    return list
end

-- O(1) raw row lookup by questId.
function Own.Row(questId)
    local g = gen()
    if type(g) ~= "table" or type(g.ByQuest) ~= "table" or type(g.Zones) ~= "table" then return nil end
    local z = g.ByQuest[questId]
    if not z then return nil end
    local shard = g.Zones[z]
    return shard and shard[questId] or nil
end

-- Decodes one packed row string into the canonical Facts table shape.
function Own.Decode(questId, raw)
    if type(raw) ~= "string" then return nil end
    local f = splitRow(raw)
    local g = gen()
    local shard = g and g.ByQuest and g.ByQuest[questId] or nil
    local level = num(f[1])
    local reqLevel = num(f[2])
    local questZone = num(f[3])
    local giverNpc = num(f[7])
    local turnInNpc = num(f[8])
    local xp = num(f[9])
    local available = (f[10] and f[10] ~= "") and f[10] or nil
    local levelBand = num(f[11])
    local name = (f[12] and f[12] ~= "") and f[12] or nil
    local objText = (f[13] and f[13] ~= "") and f[13] or nil
    local facts = {
        questId = questId,
        name = name,
        level = level,
        requiredLevel = reqLevel,
        questZone = questZone,
        xp = xp,
        giver = decodeSpot(f[4], giverNpc, (shard and shard > 0) and shard or nil),
        turnIn = decodeSpot(f[5], turnInNpc, questZone),
        objectives = decodeObjectives(questId, f[6], objText),
        objectiveLines = objText,
        available = available,
        levelBand = levelBand,
        faction = str(f[14]),
        races = strList(f[15]),
        classes = strList(f[16]),
        prereqsAll = idList(f[17]),
        prereqsAny = idList(f[18]),
        exclusive = idList(f[19]),
        tag = str(f[20]),
        source = "own",
    }
    -- A one-sided race list wins over the capital the giver stands in.
    -- A row that still has no faction is open to both sides.
    local capital = {
        [1453] = "A", [1455] = "A", [1457] = "A",
        [1454] = "H", [1456] = "H", [1458] = "H",
    }
    local sideRaces = {
        A = { "Human", "Dwarf", "NightElf", "Gnome" },
        H = { "Orc", "Scourge", "Tauren", "Troll" },
    }
    if not facts.faction and facts.races then
        local side
        for _, race in ipairs(facts.races) do
            local raceSide = (race == "Human" or race == "Dwarf" or race == "NightElf" or race == "Gnome") and "A"
                or ((race == "Orc" or race == "Scourge" or race == "Tauren" or race == "Troll") and "H" or nil)
            if raceSide and side and side ~= raceSide then
                side = nil
                break
            end
            side = raceSide or side
        end
        facts.faction = side
    end
    if not facts.faction and facts.giver and capital[facts.giver.uiMapId] then
        facts.faction = capital[facts.giver.uiMapId]
    end
    if not facts.faction then
        facts.faction = "AH"
    end
    if (facts.faction == "A" or facts.faction == "H") and not facts.races and sideRaces[facts.faction] then
        facts.races = sideRaces[facts.faction]
    end
    -- Item-started / mob-drop quests: no stationary giver. sourceItemId 0 means the ID is unknown.
    local starts = QM.Data and QM.Data.ItemStarts
    local startItem = starts and starts[questId]
    if startItem ~= nil then
        facts.itemStarted = true
        if startItem > 0 then facts.sourceItemId = startItem end
    end
    return facts
end

-- Library books that end in both Stormwind and Undercity. The compiled row
-- keeps one side; the other side is filled in when the player's faction is known.
-- Spots are map, x percent, y percent, npc id.
local function lib(map, x, y, npc)
    return { map = map, x = x, y = y, npc = npc }
end
local OWEN = lib(1458, 73.6, 33.2, 211022)
local GARION = lib(1453, 49, 86.5, 211033)
local JENNEA = lib(1453, 49.5, 85.8, 5497)
local ORAN = lib(1458, 73.6, 32.9, 7825)
local SIDE_SPOTS = {}
for _, q in ipairs({
    78124, 78127, 78142, 78143, 78145, 78146, 78147, 78148, 78149, 78150,
    79092, 79093, 79094, 79095, 79097, 79535, 79536, 79947, 79948, 79949,
    79950, 79951, 79952, 81947, 81949, 81952, 81953, 81954, 81955, 81956,
    82084, 82208, 97286,
}) do
    SIDE_SPOTS[q] = { A = { giver = GARION, turn = GARION }, H = { giver = OWEN, turn = OWEN } }
end
for _, q in ipairs({ 84394, 84395, 84396, 84397, 84398, 84399, 84400, 84401, 84402 }) do
    SIDE_SPOTS[q] = { A = { giver = JENNEA, turn = JENNEA }, H = { giver = ORAN, turn = ORAN } }
end

local function playerSide()
    local side = Own.playerSide
    if side == "A" or side == "H" then
        return side
    end
    return nil
end

local function spotOf(raw)
    if not raw then
        return nil
    end
    return {
        actor = "npc:" .. tostring(raw.npc),
        uiMapId = raw.map,
        x = raw.x / 100,
        y = raw.y / 100,
    }
end

local function forPlayer(facts)
    local side = playerSide()
    local pair = side and SIDE_SPOTS[facts.questId] and SIDE_SPOTS[facts.questId][side]
    if SIDE_SPOTS[facts.questId] and not pair then
        -- The compiled row keeps the Undercity librarian. Until the player's
        -- faction is known, do not hand that spot to an Alliance character.
        local copy = {}
        for k, v in pairs(facts) do
            copy[k] = v
        end
        copy.giver = nil
        copy.turnIn = nil
        copy.questZone = nil
        return copy
    end
    if not pair then
        return facts
    end
    local copy = {}
    for k, v in pairs(facts) do
        copy[k] = v
    end
    copy.giver = spotOf(pair.giver)
    copy.turnIn = spotOf(pair.turn)
    -- Grouping reads questZone. The compiled book row keeps Undercity.
    copy.questZone = pair.giver.map
    return copy
end

-- Cached O(1) Facts lookup for one questId.
function Own.Facts(questId)
    if type(questId) ~= "number" then return nil end
    local side = playerSide() or ""
    local key = tostring(questId) .. ":" .. side
    local cached = Own.cache[key]
    if cached ~= nil then return cached or nil end
    local raw = Own.Row(questId)
    if not raw then
        Own.cache[key] = false
        return nil
    end
    local facts = Own.Decode(questId, raw)
    facts = facts and forPlayer(facts) or nil
    Own.cache[key] = facts or false
    return facts
end

-- Merges a spot from our own table on top of a fallback spot (own values win).
local function mergeSpot(ownS, fbS)
    if not ownS then return fbS end
    if not fbS then return ownS end
    return {
        actor = ownS.actor or fbS.actor,
        name = ownS.name or fbS.name,
        areaId = ownS.areaId or fbS.areaId,
        uiMapId = ownS.uiMapId or fbS.uiMapId,
        x = ownS.x or fbS.x,
        y = ownS.y or fbS.y,
        world = ownS.world or fbS.world,
    }
end

-- Merges own objectives over the fallback list one objective at a time, matched by n
-- (else by position). Fallback type, count, targets and drop data are kept where our own
-- objective has none; fallback objectives without an own match are kept as they are.
local function mergeObjectives(ownList, fbList)
    if type(fbList) ~= "table" or #fbList == 0 then return ownList end
    local out, used = {}, {}
    for i, fb in ipairs(fbList) do
        local pick, pickAt = nil, nil
        for j, o in ipairs(ownList) do
            if not used[j] and type(o) == "table" and type(fb) == "table" and o.n and fb.n and o.n == fb.n then
                pick, pickAt = o, j
                break
            end
        end
        if not pick and type(ownList[i]) == "table" and not used[i] and not (ownList[i].n and type(fb) == "table" and fb.n) then
            pick, pickAt = ownList[i], i
        end
        if pick then
            used[pickAt] = true
            local m = {}
            if type(fb) == "table" then for k, v in pairs(fb) do m[k] = v end end
            for k, v in pairs(pick) do
                if v ~= nil and not (k == "type" and v == "other" and m.type ~= nil) then m[k] = v end
            end
            out[i] = m
        else
            out[i] = fb
        end
    end
    for j, o in ipairs(ownList) do
        if not used[j] then out[#out + 1] = o end
    end
    return out
end

-- Utility merge: our own fields take priority over a secondary Facts table.
function Own.Merge(ownF, fbF)
    if not ownF then return fbF end
    if not fbF then return ownF end
    local merged = {}
    for k, v in pairs(fbF) do merged[k] = v end
    local diff = {}
    for _, key in ipairs({ "name", "level", "requiredLevel", "xp", "questZone", "available", "levelBand", "objectiveLines" }) do
        if ownF[key] ~= nil then
            if fbF[key] ~= nil and fbF[key] ~= ownF[key] then
                diff[key] = { own = ownF[key], fallback = fbF[key] }
            end
            merged[key] = ownF[key]
        end
    end
    merged.giver = mergeSpot(ownF.giver, fbF.giver)
    merged.turnIn = mergeSpot(ownF.turnIn, fbF.turnIn)
    if ownF.objectives and #ownF.objectives > 0 then
        merged.objectives = mergeObjectives(ownF.objectives, fbF.objectives)
    end
    merged.source = "own+fallback"
    if next(diff) ~= nil then Own.diffs[ownF.questId] = diff end
    return merged
end

-- O(1) lookup helpers over pre-built maps.
function Own.AllQuestIds()
    local g = gen()
    if type(g) ~= "table" or type(g.ByQuest) ~= "table" then return {} end
    local out = {}
    for q in pairs(g.ByQuest) do out[#out + 1] = q end
    table.sort(out)
    return out
end

function Own.QuestsInZone(uiMapId)
    local g = gen()
    if type(g) ~= "table" or type(uiMapId) ~= "number" then return {} end
    local seen, out = {}, {}
    local function add(list)
        if type(list) ~= "table" then return end
        for _, id in ipairs(list) do
            if not seen[id] then
                seen[id] = true
                out[#out + 1] = id
            end
        end
    end
    add(g.ByGiverZone and g.ByGiverZone[uiMapId])
    add(g.ByQuestZone and g.ByQuestZone[uiMapId])
    add(g.ByTurnInZone and g.ByTurnInZone[uiMapId])
    table.sort(out)
    return out
end

function Own.QuestsByGiverNpc(npcId)
    local g = gen()
    local list = g and g.ByGiverNpc and g.ByGiverNpc[npcId]
    return type(list) == "table" and list or {}
end

function Own.QuestsByLevelBand(level)
    local g = gen()
    local list = g and g.ByLevelBand and g.ByLevelBand[level]
    return type(list) == "table" and list or {}
end

-- Quest level span { min, max, n } for one uiMapId, computed once per zone.
function Own.ZoneRange(uiMapId)
    if type(uiMapId) ~= "number" then return nil end
    local cached = Own.zoneRanges[uiMapId]
    if cached ~= nil then return cached or nil end
    local ids = Own.QuestsInZone(uiMapId)
    local lo, hi, n = nil, nil, 0
    for _, q in ipairs(ids) do
        local f = Own.Facts(q)
        local lvl = f and f.level
        if lvl and lvl > 0 and lvl < 70 then
            lo = lo and math.min(lo, lvl) or lvl
            hi = hi and math.max(hi, lvl) or lvl
            n = n + 1
        end
    end
    local r = n > 0 and { min = lo, max = hi, n = n } or false
    Own.zoneRanges[uiMapId] = r
    return r or nil
end

-- Dominant objective type and count for play-log telemetry.
function Own.MainType(objectives)
    if type(objectives) ~= "table" or #objectives == 0 then return nil, 0 end
    local counts, best, bestN = {}, nil, 0
    for _, o in ipairs(objectives) do
        local t = type(o) == "table" and o.type or "other"
        counts[t] = (counts[t] or 0) + 1
        if counts[t] > bestN then best, bestN = t, counts[t] end
    end
    return best, #objectives
end

-- Routing stop helpers over our own compiled tables (nil when no verified spot exists).
function Own.GiverStop(questId, title)
    local f = Own.Facts(questId)
    local s = f and f.giver
    if not (s and s.uiMapId and s.x and s.y) then return nil end
    return {
        map = s.uiMapId, x = s.x, y = s.y,
        title = title or (f.name and (f.name .. " (giver)")) or ("Quest " .. tostring(questId) .. " (giver)"),
        source = "Questmeister data",
    }
end

function Own.TurnInStop(questId, title)
    local f = Own.Facts(questId)
    local s = f and f.turnIn
    if not (s and s.uiMapId and s.x and s.y) then return nil end
    return {
        map = s.uiMapId, x = s.x, y = s.y,
        title = title or (f.name and (f.name .. " (turn-in)")) or ("Quest " .. tostring(questId) .. " (turn-in)"),
        source = "Questmeister data",
    }
end

function Own.ObjectivePoints(questId, objNum)
    local f = Own.Facts(questId)
    if not (f and type(f.objectives) == "table") then return nil, nil end
    local pts = {}
    for _, o in ipairs(f.objectives) do
        if (not objNum or o.n == objNum) and type(o.locations) == "table" then
            for _, loc in ipairs(o.locations) do
                if loc.uiMapId and loc.x and loc.y then
                    pts[#pts + 1] = { map = loc.uiMapId, x = loc.x, y = loc.y }
                end
            end
        end
    end
    if #pts == 0 and objNum then
        for _, o in ipairs(f.objectives) do
            if type(o.locations) == "table" then
                for _, loc in ipairs(o.locations) do
                    if loc.uiMapId and loc.x and loc.y then
                        pts[#pts + 1] = { map = loc.uiMapId, x = loc.x, y = loc.y }
                    end
                end
            end
        end
    end
    if #pts == 0 then return nil, nil end
    return pts, "Questmeister data"
end
