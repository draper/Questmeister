-- Logic/Eligible.lua: can this character take this quest? Built from model fields only,
-- using our own race, class and level checks.
local _, QM = ...
local Logic = QM.Logic or {}
QM.Logic = Logic

local Eligible = {}
Logic.Eligible = Eligible

local function contains(list, value)
    for _, v in ipairs(list) do
        if v == value then return true end
    end
    return false
end

-- Returns true, or false and the reason: completed, unavailable, faction, race, class, level or prereq.
-- A quest already in the log is always eligible. A quest marked available = "no" in the compiled
-- data is never offered for pickup.
function Eligible.Check(quest, player, state)
    if state and state.inLog then return true end
    if quest.available == "no" then return false, "unavailable" end
    if player.completed and player.completed[quest.id] then return false, "completed" end
    -- A one-faction quest stays hidden until the player's faction is known.
    -- An unknown faction must not open Horde or Alliance quests to everyone.
    if quest.faction and quest.faction ~= "AH" then
        if player.faction ~= "A" and player.faction ~= "H" then return false, "faction" end
        if quest.faction ~= player.faction then return false, "faction" end
    end
    if quest.races and player.race and not contains(quest.races, player.race) then
        -- A race list naming every classic race of the player's faction is faction-wide, so it is
        -- open to other races of that faction, such as Skyborne. The data layer marks such lists
        -- (factionWideA / factionWideH, plus the sides each race may join) when it decodes them.
        local races = quest.races
        local wide
        if player.faction == "A" then
            wide = races.factionWideA
        elseif player.faction == "H" then
            wide = races.factionWideH
        else
            wide = races.factionWideA and races.factionWideH
        end
        local sides = races.sidesOf and races.sidesOf[player.race]
        local allowed = sides == nil or sides == "AH" or sides == player.faction
        if not (wide and allowed) then return false, "race" end
    end
    if quest.classes and player.class and not contains(quest.classes, player.class) then return false, "class" end
    if player.level < (quest.minLevel or 1) then return false, "level" end
    -- Prerequisites carried on the quest, same rules as Logic/Rules.lua Rules.Check.
    local done = player.completed
    if type(done) == "table" then
        for _, id in ipairs(quest.prereqsAll or {}) do
            if not done[id] then return false, "prereq" end
        end
        local any = quest.prereqsAny
        if any and #any > 0 then
            local hit = false
            for _, id in ipairs(any) do
                if done[id] then hit = true break end
            end
            if not hit then return false, "prereq" end
        end
    end
    return true
end
