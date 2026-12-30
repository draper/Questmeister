-- Data/Races.lua: single source of truth for playable races and their factions.
-- Used by the addon at runtime and parsed directly by tools/build_data_tier.py.
local _, QM = ...
local Data = QM.Data or {}
QM.Data = Data

local Races = {}
Data.Races = Races

-- Every playable race token (UnitRace second return value):
--   sides:   "A" (Alliance), "H" (Horde), or "AH" (either faction; player's faction decides)
--   bit:     classic race bitmask bit (nil when not in the 8-bit classic mask)
--   aliases: lowercase input names accepted by the data builder
Races.LIST = {
    { token = "Human",    sides = "A",  bit = 1,   aliases = { "human" } },
    { token = "Orc",      sides = "H",  bit = 2,   aliases = { "orc" } },
    { token = "Dwarf",    sides = "A",  bit = 4,   aliases = { "dwarf" } },
    { token = "NightElf", sides = "A",  bit = 8,   aliases = { "night elf", "nightelf" } },
    { token = "Scourge",  sides = "H",  bit = 16,  aliases = { "undead", "scourge" } },
    { token = "Tauren",   sides = "H",  bit = 32,  aliases = { "tauren" } },
    { token = "Gnome",    sides = "A",  bit = 64,  aliases = { "gnome" } },
    { token = "Troll",    sides = "H",  bit = 128, aliases = { "troll" } },
    { token = "Skyborne", sides = "AH", bit = nil, aliases = { "skyborne" } },
}

Races.BY_TOKEN = {}
Races.SIDES = {}
Races.BY_SIDE = { A = {}, H = {} }
Races.CLASSIC_BY_SIDE = { A = {}, H = {} }

for _, entry in ipairs(Races.LIST) do
    Races.BY_TOKEN[entry.token] = entry
    Races.SIDES[entry.token] = entry.sides
    if entry.sides == "A" or entry.sides == "AH" then
        Races.BY_SIDE.A[#Races.BY_SIDE.A + 1] = entry.token
    end
    if entry.sides == "H" or entry.sides == "AH" then
        Races.BY_SIDE.H[#Races.BY_SIDE.H + 1] = entry.token
    end
    if entry.bit then
        if entry.sides == "A" then
            Races.CLASSIC_BY_SIDE.A[#Races.CLASSIC_BY_SIDE.A + 1] = entry.token
        elseif entry.sides == "H" then
            Races.CLASSIC_BY_SIDE.H[#Races.CLASSIC_BY_SIDE.H + 1] = entry.token
        end
    end
end

-- Returns "A" or "H" for a race locked to one faction, or nil for dual-faction/unknown races.
function Races.sideOf(race)
    local sides = race and Races.SIDES[race] or nil
    if sides == "A" or sides == "H" then
        return sides
    end
    return nil
end

-- True when race may belong to side ("A" or "H"). Dual-faction races return true for both.
-- Unknown race tokens are not rejected here so future races on a known faction stay eligible.
function Races.allowedOnSide(race, side)
    if side ~= "A" and side ~= "H" then
        return false
    end
    local sides = race and Races.SIDES[race] or nil
    if not sides then
        return true
    end
    return sides == side or sides == "AH"
end

-- Infer a single faction ("A" or "H") from a quest's race list when the races locked to
-- one faction all agree. Dual-faction races (Skyborne) neither set nor cancel that faction.
-- An unknown race, or a list with no one-faction race, leaves the faction unknown (nil).
function Races.inferFaction(raceList)
    if type(raceList) ~= "table" or #raceList == 0 then
        return nil
    end
    local side
    for _, race in ipairs(raceList) do
        local sides = Races.SIDES[race]
        if sides == "A" or sides == "H" then
            if side and side ~= sides then
                return nil
            end
            side = sides
        elseif sides ~= "AH" then
            return nil
        end
    end
    return side
end

-- True when raceList covers every classic race of side ("A" or "H"), meaning the list
-- represents a faction-wide restriction rather than a genuinely race-specific quest.
function Races.isFactionWide(raceList, side)
    local classic = side and Races.CLASSIC_BY_SIDE[side] or nil
    if type(raceList) ~= "table" or not classic or #classic == 0 then
        return false
    end
    local have = {}
    for _, r in ipairs(raceList) do
        have[r] = true
    end
    for _, r in ipairs(classic) do
        if not have[r] then
            return false
        end
    end
    return true
end

-- Marks a decoded race list with the sides whose every classic race it names, so a reader
-- that only sees the quest's model fields can tell a faction-wide list from a race-specific one.
-- The marks are fields on the list table; the listed races and #list stay as compiled.
function Races.markFactionWide(raceList)
    if type(raceList) ~= "table" or #raceList == 0 then
        return raceList
    end
    raceList.factionWideA = Races.isFactionWide(raceList, "A") or nil
    raceList.factionWideH = Races.isFactionWide(raceList, "H") or nil
    if raceList.factionWideA or raceList.factionWideH then
        raceList.sidesOf = Races.SIDES
    end
    return raceList
end

-- True when playerRace (on playerFaction, "A"/"H"/nil) satisfies a quest's raceList.
-- Direct membership always passes. Otherwise, a faction-wide classic list is open to
-- every race allowed on the player's faction (including dual-faction races like Skyborne).
function Races.matches(raceList, playerRace, playerFaction)
    if type(raceList) ~= "table" or #raceList == 0 or not playerRace then
        return true
    end
    for _, r in ipairs(raceList) do
        if r == playerRace then
            return true
        end
    end
    if playerFaction == "A" or playerFaction == "H" then
        return Races.allowedOnSide(playerRace, playerFaction) and Races.isFactionWide(raceList, playerFaction)
    end
    return Races.isFactionWide(raceList, "A") and Races.isFactionWide(raceList, "H")
end
