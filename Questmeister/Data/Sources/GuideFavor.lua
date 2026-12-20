-- Data/Sources/GuideFavor.lua: guide favor rows for the optimizer. Pure Lua 5.1, no game calls.
-- A row says how often outside leveling guides take a quest at a level band:
--   { questId, levelBand, favor } with favor = both | one | skipped | absent | none.
-- Only those three fields are kept: a row with any other field is refused, so no guide steps,
-- text, waypoints or ordering can come in through this door. Rows load from the public table
-- (populated) or a private table handed in by Data/Game.lua.
local _, QM = ...
QM.Data = QM.Data or {}

local F = { rows = {}, byQuest = {}, source = "none", refused = 0 }
QM.Data.GuideFavor = F

local FAVOR = { both = true, one = true, skipped = true, absent = true, none = true }
local FIELDS = { questId = true, levelBand = true, favor = true }

local function band(s)
    if type(s) ~= "string" then return nil end
    local lo, hi = string.match(s, "^(%d+)%-(%d+)$")
    lo, hi = tonumber(lo), tonumber(hi)
    if not lo or lo > hi then return nil end
    return lo, hi
end

-- Returns a clean copy of one row, or nil and why it was refused.
function F.Clean(row)
    if type(row) ~= "table" then return nil, "not a table" end
    for k in pairs(row) do
        if not FIELDS[k] then return nil, "field " .. tostring(k) .. " is not allowed" end
    end
    local id = row.questId
    if type(id) ~= "number" or id <= 0 or id % 1 ~= 0 then return nil, "bad questId" end
    if not band(row.levelBand) then return nil, "bad levelBand" end
    if not FAVOR[row.favor] then return nil, "bad favor" end
    return { questId = id, levelBand = row.levelBand, favor = row.favor }
end

-- Loads rows from { rows = { ... } } or a plain list. Returns the count kept and refused.
function F.Load(t, source)
    local list = type(t) == "table" and (type(t.rows) == "table" and t.rows or t) or {}
    F.rows, F.byQuest, F.refused = {}, {}, 0
    for _, row in ipairs(list) do
        local clean = F.Clean(row)
        if clean then
            F.rows[#F.rows + 1] = clean
            local per = F.byQuest[clean.questId] or {}
            F.byQuest[clean.questId] = per
            per[#per + 1] = clean
        else
            F.refused = F.refused + 1
        end
    end
    F.source = source or "public"
    return #F.rows, F.refused
end

-- The favor for a quest at a level: the row whose band holds the level, else "none".
function F.Favor(questId, level)
    for _, row in ipairs(F.byQuest[questId] or {}) do
        local lo, hi = band(row.levelBand)
        if level == nil or (level >= lo and level <= hi) then return row.favor end
    end
    return "none"
end

-- Rows for some quests (all rows when questIds is nil), optionally only bands holding level.
function F.Select(questIds, level)
    local out = {}
    local function take(row)
        local lo, hi = band(row.levelBand)
        if level == nil or (level >= lo and level <= hi) then
            out[#out + 1] = { questId = row.questId, levelBand = row.levelBand, favor = row.favor }
        end
    end
    if type(questIds) == "table" then
        for _, id in ipairs(questIds) do
            for _, row in ipairs(F.byQuest[id] or {}) do take(row) end
        end
    else
        for _, row in ipairs(F.rows) do take(row) end
    end
    return out
end
