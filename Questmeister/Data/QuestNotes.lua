-- Data/QuestNotes.lua: display-only notes for quest pickups and escort starts.
-- Coordinates are map percentages and only decide whether a note applies; they do not change routing.
local _, QM = ...
QM.Data = QM.Data or {}

local N = {}
QM.QuestNotes = N

N.list = {
    [5821] = {
        map = 1443, x = 66.5, y = 37.5,
        text = "Cork Gizelton travels with his caravan. He offers this quest only while stopped here, so wait for him if the road is empty.",
        detail = "Before coming here, the caravan rests about 10 minutes near Kormek's Hut (60.4, 38.2), but the quest isn't offered there.",
        -- Longest first; narrow displays use the first one that fits whole.
        compact = { "Wait for the caravan", "Wait for caravan", "Caravan stop" },
        row = "Wait for caravan",
    },
}
QM.Data.QuestNotes = N.list

local pickup = { pick = true, pickup = true, accept = true, ["pick up"] = true }
local objective = { quest = true, questing = true, obj = true, go = true }

function N.Has(qid)
    return N.list[tonumber(qid) or 0] ~= nil
end

function N.Full(note)
    if not note then return nil end
    if note.detail and note.detail ~= "" then
        return note.text .. " " .. note.detail
    end
    return note.text
end

local function atPickup(note, dest)
    if type(dest) ~= "table" then return false end
    local map = tonumber(dest.map or dest.uiMapId)
    local x, y = tonumber(dest.x), tonumber(dest.y)
    if not (map and x and y) then return false end
    return map == note.map
        and math.abs(x - note.x / 100) < 0.001
        and math.abs(y - note.y / 100) < 0.001
end

-- dest uses 0-1 map fractions. A pickup without a destination still shows its note;
-- an objective step shows it only when it points at the pickup spot.
function N.Get(qid, kind, dest, row)
    local note = N.list[tonumber(qid) or 0]
    if not note then return nil end
    kind = string.lower(tostring(kind or ""))
    if type(row) == "table" then
        if row.turnin then return nil end
    end
    if pickup[kind] then
        if dest ~= nil and not atPickup(note, dest) then return nil end
        return note
    end
    if objective[kind] then
        if type(row) == "table" then
            if row.isComplete then return nil end
            if type(QM.questReadyForTurnIn) == "function" and QM.questReadyForTurnIn(row) then
                return nil
            end
        end
        local id = tonumber(qid)
        local live = id and QM.NAV and QM.NAV.byID and QM.NAV.byID[id]
        if live and live ~= row and type(QM.questReadyForTurnIn) == "function" and QM.questReadyForTurnIn(live) then
            return nil
        end
        if atPickup(note, dest) then return note end
    end
    return nil
end
