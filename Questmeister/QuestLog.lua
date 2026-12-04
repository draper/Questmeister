-- Questmeister QuestLog.lua (moved from GrokbotConnect.lua 0.6.10 lines 6387-6780; names changed and split edits listed in README).
local _, QM = ...
local QUESTLOG_DEFAULTS, asNumber, eliteGoesLast, pcallVal, public, questPickList = QM.QUESTLOG_DEFAULTS, QM.asNumber, QM.eliteGoesLast, QM.pcallVal, QM.public, QM.questPickList
local settingOn = QM.settingOn

-- Quest log by zone (0.3.3). Shows the CURRENT character's live quest log
-- grouped by zone. The zone the player is standing in is listed first (even
-- when it holds fewer quests, or none), then every other zone by descending
-- quest count. Ties are broken by zone name, A to Z, ignoring case. Quests
-- with no zone go last in an "Unknown zone" group.
-- Zone of a quest = the quest log header it sits under (the same zone
-- headings the game's own quest log shows). Nothing is looked up or invented.
-- Current zone = GetRealZoneText(), then GetZoneText(), then the names of the
-- C_Map map under the player (zone map, or the zone map above a dungeon or
-- micro map). Rows keep the pick list's elite / wanted / dungeon / Skip tags,
-- XP and giver coordinates when the quest ID is on the pick list. The Lakeshire
-- pick list itself is not changed. /questmeister quests is the canonical
-- command that toggles the panel. Bare quest, log, and questlog are aliases
-- of quests. /questmeister quests print writes the same list to chat
-- (quest print, log print, and questlog print are aliases).
-- /questmeister picks or list still opens the Lakeshire pick list.
-- Elite quests are hidden on this log by default (showEliteQuests = false).
-- /questmeister quests elites, or the frame checkbox, shows them.
-- The panel shows each zone as a titled header, with quest buttons nested
-- and indented under that header.
local QUESTLOG_UNKNOWN_ZONE = "Unknown zone"
-- Max quest buttons drawn on the zone-grouped frame. Zone headers are
-- not counted in this cap. Extra quests are omitted and a note is shown.
local QUESTLOG_BUTTON_CAP = 40

local questLogHeaders = {}
local questLogButtons = {}
local questLogNotes = {}

local function questZoneKey(name)
    if type(name) ~= "string" then
        return nil
    end
    local k = string.lower(strtrim(name))
    if k == "" then
        return nil
    end
    return k
end

-- Ordered names that mean "the zone the player is in now". Returns the list
-- of lowercase keys (best match first) and one display name.
local function currentZoneCandidates()
    local keys = {}
    local seen = {}
    local label
    local function add(name)
        name = public(name)
        local k = questZoneKey(name)
        if k and not seen[k] then
            seen[k] = true
            keys[#keys + 1] = k
            if not label then
                label = name
            end
        end
    end
    add(pcallVal(GetRealZoneText))
    add(pcallVal(GetZoneText))
    if C_Map and C_Map.GetBestMapForUnit and C_Map.GetMapInfo then
        local mapID = public(pcallVal(C_Map.GetBestMapForUnit, "player"))
        local hops = 0
        while mapID and mapID ~= 0 and hops < 6 do
            hops = hops + 1
            local info = pcallVal(C_Map.GetMapInfo, mapID)
            if type(info) ~= "table" then
                break
            end
            local mapType = public(info.mapType)
            if mapType and mapType < 3 then
                break -- continent, world, cosmic: not a zone
            end
            add(info.name)
            if mapType == 3 then
                break -- zone map reached
            end
            mapID = public(info.parentMapID)
        end
    end
    return keys, label
end

-- Pure ranking. rows: array of { zone = "Name" or nil, ... } in quest log
-- order. candidates: ordered lowercase zone keys for the current zone.
-- label: display name used if no quest sits in the current zone.
-- Returns an array of groups { zone, rows, current, empty, unknown }.
local function rankQuestZones(rows, candidates, label)
    local byKey = {}
    local groups = {}
    local unknown
    for _, row in ipairs(rows or {}) do
        local k = questZoneKey(row.zone)
        local g
        if k then
            g = byKey[k]
            if not g then
                g = { zone = row.zone, key = k, rows = {} }
                byKey[k] = g
                groups[#groups + 1] = g
            end
        else
            if not unknown then
                unknown = { zone = QUESTLOG_UNKNOWN_ZONE, key = "", rows = {}, unknown = true }
            end
            g = unknown
        end
        g.rows[#g.rows + 1] = row
    end

    local current
    for _, k in ipairs(candidates or {}) do
        if byKey[k] then
            current = byKey[k]
            break
        end
    end
    local others = {}
    for _, g in ipairs(groups) do
        if g ~= current then
            others[#others + 1] = g
        end
    end
    table.sort(others, function(a, b)
        if #a.rows ~= #b.rows then
            return #a.rows > #b.rows
        end
        return a.key < b.key
    end)

    local out = {}
    if current then
        current.current = true
        out[#out + 1] = current
    elseif label then
        out[#out + 1] = { zone = label, key = "", rows = {}, current = true, empty = true }
    end
    for _, g in ipairs(others) do
        out[#out + 1] = g
    end
    if unknown then
        out[#out + 1] = unknown
    end
    return out
end

-- Live elite tag from the quest log APIs already used here. Not a ForeverDB lookup.
-- Checks C_QuestLog.GetInfo fields, C_QuestLog.GetQuestTagInfo, GetQuestTagInfo,
-- and GetQuestLogTitle's quest tag (the classic "Elite" string). Tag id 1 is Elite.
local function liveQuestIsElite(info, questID, logIndex)
    if type(info) == "table" then
        if public(info.isElite) or public(info.elite) then
            return true
        end
        local keys = { "questTag", "tag", "tagName", "questType" }
        for _, key in ipairs(keys) do
            local v = public(info[key])
            if type(v) == "string" and string.lower(v) == "elite" then
                return true
            end
        end
        local tagID = public(info.tagID) or public(info.questTagID)
        if tagID == 1 then
            return true
        end
    end
    if C_QuestLog and C_QuestLog.GetQuestTagInfo then
        local a, b = pcallVal(C_QuestLog.GetQuestTagInfo, questID)
        if type(a) == "table" then
            if public(a.isElite) then
                return true
            end
            local name = public(a.tagName) or public(a.name)
            if type(name) == "string" and string.lower(name) == "elite" then
                return true
            end
            if public(a.tagID) == 1 then
                return true
            end
        elseif type(a) == "number" and a == 1 then
            return true
        elseif type(a) == "string" and string.lower(a) == "elite" then
            return true
        end
        if type(b) == "string" and string.lower(b) == "elite" then
            return true
        end
    end
    if type(GetQuestTagInfo) == "function" then
        local tagID, tagName = pcallVal(GetQuestTagInfo, questID)
        if public(tagID) == 1 then
            return true
        end
        if type(tagName) == "string" and string.lower(tagName) == "elite" then
            return true
        end
        if type(tagID) == "string" and string.lower(tagID) == "elite" then
            return true
        end
    end
    if logIndex and type(GetQuestLogTitle) == "function" then
        local _title, _level, questTag = pcallVal(GetQuestLogTitle, logIndex)
        if type(questTag) == "string" and string.lower(questTag) == "elite" then
            return true
        end
    end
    return false
end

local function eliteQuestsShown()
    return settingOn("showEliteQuests", QUESTLOG_DEFAULTS.showEliteQuests)
end

-- Also treats a pick-list type of elite as elite, which is how the row text
-- already labeled those IDs, without a new data lookup.
local function questRowIsElite(row, pickByID)
    if type(row) == "table" and row.isElite then
        return true
    end
    local pick = type(pickByID) == "table" and row and pickByID[row.questID]
    if type(pick) == "table" then
        local qtype = string.lower(tostring(pick.type or pick.qtype or ""))
        if qtype == "elite" then
            return true
        end
    end
    return false
end

local function sortRowsElitesLast(rows, pickByID)
    local normal = {}
    local elites = {}
    for _, row in ipairs(rows or {}) do
        if questRowIsElite(row, pickByID) and eliteGoesLast(row.level) then
            elites[#elites + 1] = row
        else
            normal[#normal + 1] = row
        end
    end
    local out = {}
    for _, row in ipairs(normal) do
        out[#out + 1] = row
    end
    for _, row in ipairs(elites) do
        out[#out + 1] = row
    end
    return out
end

-- Live quest log. Zone = the header row above each quest.
local function readLiveQuestLog()
    local rows = {}
    if not (C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo) then
        return rows
    end
    local n = pcallVal(C_QuestLog.GetNumQuestLogEntries) or 0
    local header
    for i = 1, n do
        local info = pcallVal(C_QuestLog.GetInfo, i)
        if type(info) == "table" then
            if info.isHeader then
                header = public(info.title)
            else
                local qid = public(info.questID)
                if qid and qid > 0 then
                    local objectives = {}
                    local objs = pcallVal(C_QuestLog.GetQuestObjectives, qid)
                    if type(objs) == "table" then
                        for oi, o in ipairs(objs) do
                            local have = asNumber(o.numFulfilled) or asNumber(o.fulfilled)
                            local need = asNumber(o.numRequired) or asNumber(o.required)
                            local text = public(o.text)
                            local typ = public(o.type)
                            local finished = public(o.finished)
                            if type(GetQuestLogLeaderBoard) == "function" then
                                local t2, typ2, fin2, have2, need2 = pcallVal(GetQuestLogLeaderBoard, oi, i)
                                if (not text or text == "") and t2 then
                                    text = public(t2)
                                end
                                if typ == nil and typ2 ~= nil then
                                    typ = public(typ2)
                                end
                                if finished == nil and fin2 ~= nil then
                                    finished = public(fin2)
                                end
                                have = have or asNumber(have2)
                                need = need or asNumber(need2)
                            end
                            if (not have or not need) and text then
                                local ta, tb = string.match(tostring(text), "(%d+)%s*/%s*(%d+)")
                                have = have or tonumber(ta)
                                need = need or tonumber(tb)
                            end
                            objectives[#objectives + 1] = {
                                text = text,
                                type = typ,
                                finished = finished,
                                have = have,
                                need = need,
                                index = oi,
                            }
                        end
                    elseif type(GetQuestLogLeaderBoard) == "function" then
                        local nObj = asNumber(pcallVal(GetNumQuestLeaderBoards, i)) or 0
                        for oi = 1, nObj do
                            local text, typ, finished, have, need = pcallVal(GetQuestLogLeaderBoard, oi, i)
                            objectives[#objectives + 1] = {
                                text = public(text),
                                type = public(typ),
                                finished = public(finished),
                                have = asNumber(have),
                                need = asNumber(need),
                            }
                        end
                    end
                    rows[#rows + 1] = {
                        questID = qid,
                        title = public(info.title),
                        level = public(info.level),
                        isComplete = public(pcallVal(C_QuestLog.IsComplete, qid)),
                        suggestedGroup = public(info.suggestedGroup),
                        isElite = liveQuestIsElite(info, qid, i),
                        zone = header,
                        logSlot = i,
                        objectives = objectives,
                    }
                end
            end
        end
    end
    return rows
end

local function questLogPickByID()
    local map = {}
    for _, e in ipairs(questPickList()) do
        if type(e) == "table" and e.questID then
            map[e.questID] = e
        end
    end
    return map
end

local function questLogRowText(row, pickByID)
    local pick = pickByID[row.questID]
    local title = tostring(row.title or ("Quest " .. tostring(row.questID)))
    local tags = ""
    if string.lower(string.sub(title, 1, 7)) == "wanted:" then
        tags = tags .. " [Wanted]"
    end
    if questRowIsElite(row, pickByID) then
        tags = tags .. " [ELITE]"
    end
    if pick then
        local qtype = string.lower(tostring(pick.type or pick.qtype or ""))
        if pick.dungeon or qtype == "dungeon" then
            tags = tags .. " [Dungeon]"
        elseif pick.raid or qtype == "raid" then
            tags = tags .. " [Raid]"
        end
        if pick.skip then
            tags = tags .. " [Skip]"
        end
    end
    local needsGroup = questRowIsElite(row, pickByID)
    if pick then
        local qtype = string.lower(tostring(pick.type or pick.qtype or ""))
        if pick.dungeon or pick.raid or qtype == "dungeon" or qtype == "raid" then
            needsGroup = true
        end
    end
    if tonumber(row.suggestedGroup) and tonumber(row.suggestedGroup) > 1 then
        needsGroup = true
        tags = tags .. " [Group " .. tostring(row.suggestedGroup) .. "]"
    elseif needsGroup then
        tags = tags .. " [Group]"
    else
        tags = tags .. " [Solo]"
    end
    if row.isComplete then
        tags = tags .. " [Complete]"
    end
    local extra = ""
    if pick and pick.xp then
        extra = extra .. "  " .. tostring(pick.xp) .. " XP"
    end
    if pick and pick.x and pick.y then
        extra = extra .. string.format("  giver %.1f, %.1f", tonumber(pick.x) or 0, tonumber(pick.y) or 0)
    end
    return string.format("L%s  %s (%s)%s%s", tostring(row.level or "?"), title, tostring(row.questID), tags, extra)
end


-- Shared with the files after this one in the TOC (split plumbing, not an API).
QM.QUESTLOG_BUTTON_CAP = QUESTLOG_BUTTON_CAP
QM.QUESTLOG_UNKNOWN_ZONE = QUESTLOG_UNKNOWN_ZONE
QM.currentZoneCandidates = currentZoneCandidates
QM.eliteQuestsShown = eliteQuestsShown
QM.questLogButtons = questLogButtons
QM.questLogHeaders = questLogHeaders
QM.questLogNotes = questLogNotes
QM.questLogPickByID = questLogPickByID
QM.questLogRowText = questLogRowText
QM.questRowIsElite = questRowIsElite
QM.questZoneKey = questZoneKey
QM.rankQuestZones = rankQuestZones
QM.readLiveQuestLog = readLiveQuestLog
QM.sortRowsElitesLast = sortRowsElitesLast
