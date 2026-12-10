-- Questmeister PickList.lua (moved from GrokbotConnect.lua 0.6.10 lines 5671-6386; names changed and split edits listed in README).
local _, QM = ...
local INTEGRATION_DEFAULTS, characterKey, currentZoneName, db, liveQuestRow, pcallVal = QM.INTEGRATION_DEFAULTS, QM.characterKey, QM.currentZoneName, QM.db, QM.liveQuestRow, QM.pcallVal
local public, questReadyForTurnIn, settingOn, spfApi, telemetrySnapshot, turnInStopFor = QM.public, QM.questReadyForTurnIn, QM.settingOn, QM.spfApi, QM.telemetrySnapshot, QM.turnInStopFor

-- Quest pick list (0.3.3). Ordered recommendations. Ranked by XP at the
-- character's level and level fit, with kill-and-turn-in quests above
-- collect-step quests. Collect-step quests (gather N items, like Seasoned
-- Wolf Kabobs / Lean Wolf Flanks) are tagged Skip. Faction reputation is
-- not applied. Each row is a button. A click selects that row and calls
-- Questmeister.RouteTo with the giver's uiMapID and x, y from ForeverDB
-- 0.80.0 player-seen starts (percentages; RouteTo converts them to 0-1),
-- which calls ShortestPathForever.API.Navigate when the integration
-- checkbox is on. Does not modify Shortest Path Forever.
-- Dungeon/raid flag: EverlookDB type dungeon or raid, or instance_map
-- not 0. ForeverDB QuestXP.lua ns.qxp.dmul = 1.96 is the dungeon/raid XP
-- multiplier on the curve, not a per-quest flag. Include dungeon and raid
-- quests is opt-in under Integrations, default off. Off: those rows are
-- grayed and cannot be selected. On: they show a Dungeon or Raid tag and
-- can be selected. /questmeister picks or list toggles the window.
local QUEST_PICK_PLAYER_LEVEL = 23
local QUEST_PICK_LIST_DEFAULT = {
    -- Lakeshire, Redridge (uiMapID 1433). Kill-and-turn-in first, then
    -- other non-collect, then collect-step tagged Skip, then dungeon.
    {
        questID = 169,
        name = "WANTED: Gath'Ilzogg",
        level = 26,
        reqLevel = 15,
        xp = 2650,
        zone = "Redridge Mountains",
        giver = "Wanted poster",
        map = 1433,
        x = 24.5,
        y = 46.3,
        kind = "kill",
        type = "elite",
        instance_map = 0,
        note = "Kill Gath'Ilzogg and turn in the head.",
    },
    {
        questID = 180,
        name = "WANTED: Lieutenant Fangore",
        level = 26,
        reqLevel = 15,
        xp = 2650,
        zone = "Redridge Mountains",
        giver = "Wanted poster",
        map = 1433,
        x = 21.6,
        y = 46.6,
        kind = "kill",
        type = "normal",
        instance_map = 0,
        note = "Kill Lieutenant Fangore and turn in the paw.",
    },
    {
        questID = 95999,
        name = "WANTED: Incinerator Gar'im",
        level = 25,
        reqLevel = 16,
        xp = 2550,
        zone = "Redridge Mountains",
        giver = "Wanted poster",
        map = 1433,
        x = 24.4,
        y = 46.3,
        kind = "kill",
        type = "elite",
        instance_map = 0,
        note = "Named kill; turn in the broken staff. Forever quest.",
    },
    {
        questID = 178,
        name = "Theocritus' Retrieval",
        level = 23,
        reqLevel = 15,
        xp = 1400,
        zone = "Redridge Mountains",
        giver = "Faded Shadowhide Pendant",
        map = 1433,
        x = 23.9,
        y = 47.8,
        kind = "item",
        type = "normal",
        instance_map = 0,
        note = "Starts from item 1962. Deliver the pendant to Theocritus.",
    },
    {
        questID = 118,
        name = "The Price of Shoes",
        level = 18,
        reqLevel = 14,
        xp = 340,
        zone = "Redridge Mountains",
        giver = "Verner Osgood",
        map = 1433,
        x = 25.9,
        y = 47.4,
        kind = "delivery",
        type = "normal",
        instance_map = 0,
        note = "Deliver Verner's Note to Smith Argus in Goldshire.",
    },
    {
        questID = 91,
        name = "Solomon's Law",
        level = 23,
        reqLevel = 17,
        xp = 1850,
        zone = "Redridge Mountains",
        giver = "Bailiff Conacher",
        map = 1433,
        x = 24.5,
        y = 44.3,
        kind = "collect",
        skip = true,
        type = "normal",
        instance_map = 0,
        note = "Collect 10 Shadowhide Pendants.",
    },
    {
        questID = 98387,
        name = "Blackrock Blockade",
        level = 21,
        reqLevel = 18,
        xp = 1650,
        zone = "Redridge Mountains",
        giver = "Marshal Marris",
        map = 1433,
        x = 28.3,
        y = 49.0,
        kind = "collect",
        skip = true,
        type = "normal",
        instance_map = 0,
        note = "Collect 8 Stolen Weapons and 10 Blackrock Supplies. Forever quest.",
    },
    {
        questID = 150,
        name = "Murloc Poachers",
        level = 20,
        reqLevel = 20,
        xp = 1550,
        zone = "Redridge Mountains",
        giver = "Dockmaster Baren",
        map = 1433,
        x = 22.7,
        y = 47.3,
        kind = "collect",
        skip = true,
        type = "normal",
        instance_map = 0,
        note = "Collect 8 Murloc Fins.",
    },
    {
        questID = 92,
        name = "Redridge Goulash",
        level = 18,
        reqLevel = 15,
        xp = 1350,
        zone = "Redridge Mountains",
        giver = "Chef Breanna",
        map = 1433,
        x = 17.6,
        y = 44.0,
        kind = "collect",
        skip = true,
        type = "normal",
        instance_map = 0,
        note = "Collect condor meat, goretusk snouts, and spider meat. Same kind of step as Lean Wolf Flanks.",
    },
    {
        questID = 127,
        name = "Selling Fish",
        level = 21,
        reqLevel = 16,
        xp = 1250,
        zone = "Redridge Mountains",
        giver = "Dockmaster Baren",
        map = 1433,
        x = 22.7,
        y = 47.3,
        kind = "collect",
        skip = true,
        type = "normal",
        instance_map = 0,
        note = "Collect 10 Spotted Sunfish.",
    },
    {
        questID = 386,
        name = "What Comes Around...",
        level = 25,
        reqLevel = 22,
        xp = 4200,
        zone = "The Stockade",
        giver = "Guard Berton",
        map = 1433,
        x = 21.3,
        y = 46.7,
        kind = "kill",
        type = "dungeon",
        instance_map = 34,
        dungeon = true,
        dungeonName = "The Stockade",
        note = "Dungeon quest. Bring Targorr the Dread's head to Guard Berton.",
    },
}

local questPickFrame
local questPickButtons = {}
local questPickSelected = nil

local function questPickList()
    local store = db()
    local custom = store.questPickList
    if type(custom) == "table" and custom[1] ~= nil then
        return custom
    end
    return QUEST_PICK_LIST_DEFAULT
end

-- Survivability: elites are demoted when equipped item level is more than
-- GEAR_LEVEL_SLACK below the character's level. If gear is safe, an elite
-- whose quest level is within SMALL_QUEST_LEVEL_GAP of the character can
-- stay with the non-elites. No ForeverDB gear scores are used.
local GEAR_LEVEL_SLACK = 4
local SMALL_QUEST_LEVEL_GAP = 2

local function playerLevelNow()
    local lvl = public(UnitLevel("player"))
    if type(lvl) == "number" and lvl > 0 then
        return lvl
    end
    return QUEST_PICK_PLAYER_LEVEL
end

local function liveSlotItemLevel()
    local first = INVSLOT_FIRST_EQUIPPED or 1
    local last = INVSLOT_LAST_EQUIPPED or 19
    local sum, n = 0, 0
    for slot = first, last do
        local link = public(pcallVal(GetInventoryItemLink, "player", slot))
        if link then
            local _name, _link, _quality, itemLevel = pcallVal(C_Item.GetItemInfo, link)
            itemLevel = public(itemLevel)
            if type(itemLevel) == "number" and itemLevel > 0 then
                sum = sum + itemLevel
                n = n + 1
            end
        end
    end
    if n > 0 then
        return sum / n, "live-slots"
    end
    return nil, "none"
end

local function liveEquippedItemLevel()
    local avg, avgEq = pcallVal(GetAverageItemLevel)
    avgEq = public(avgEq)
    avg = public(avg)
    if type(avgEq) == "number" and avgEq > 0 then
        return avgEq, "live"
    end
    if type(avg) == "number" and avg > 0 then
        return avg, "live-average"
    end
    local slotAvg, slotSrc = liveSlotItemLevel()
    if slotAvg then
        return slotAvg, slotSrc
    end
    local key = characterKey()
    local snap = key and telemetrySnapshot(key) -- Questmeister, read-only, optional
    local g = snap and snap.gear
    if type(g) == "table" then
        if type(g.equippedItemLevel) == "number" and g.equippedItemLevel > 0 then
            return g.equippedItemLevel, "snapshot"
        end
        if type(g.averageItemLevel) == "number" and g.averageItemLevel > 0 then
            return g.averageItemLevel, "snapshot-average"
        end
        local sum, n = 0, 0
        if type(g.equipped) == "table" then
            for _, it in ipairs(g.equipped) do
                if type(it) == "table" and type(it.itemLevel) == "number" and it.itemLevel > 0 then
                    sum = sum + it.itemLevel
                    n = n + 1
                end
            end
        end
        if n > 0 then
            return sum / n, "snapshot-slots"
        end
    end
    return nil, "none"
end

local function gearSafeForElites()
    local ilvl, src = liveEquippedItemLevel()
    local lvl = playerLevelNow()
    if not ilvl then
        return false, nil, src
    end
    return ilvl >= (lvl - GEAR_LEVEL_SLACK), ilvl, src
end

-- True when an elite should be ranked below non-elites.
local function eliteGoesLast(questLevel)
    local safe = gearSafeForElites()
    if not safe then
        return true
    end
    local lvl = playerLevelNow()
    local q = tonumber(questLevel) or lvl
    return math.abs(q - lvl) > SMALL_QUEST_LEVEL_GAP
end

local function pickIsElite(entry)
    if type(entry) ~= "table" then
        return false
    end
    local qtype = string.lower(tostring(entry.type or entry.qtype or ""))
    return qtype == "elite"
end

local function pickNeedsGroup(entry)
    if pickIsElite(entry) then
        return true
    end
    if questPickDungeonKind(entry) then
        return true
    end
    return false
end

local function pickKindRank(entry)
    if questPickDungeonKind(entry) then
        return 4
    end
    if entry.skip or entry.kind == "collect" then
        return 3
    end
    if entry.kind == "kill" then
        return 1
    end
    return 2
end

local function pickInCurrentZone(entry)
    local here = currentZoneName()
    if type(here) ~= "string" or here == "" or here == "Unknown" then
        return false
    end
    local z = entry.zone
    if type(z) ~= "string" then
        return false
    end
    return string.lower(z) == string.lower(here)
end

-- Display and /quest N use this order. Travel (current zone) first, then
-- survivability (demoted elites last), then the existing kill / skip /
-- dungeon and XP order. Reputation is not used. Quest 20 is not boosted.
local function rankedQuestPickList()
    local src = questPickList()
    local wrapped = {}
    local SUP = QM.SUPPRESS
    for i, entry in ipairs(src) do
        if type(entry) == "table" and not (SUP and SUP.is(entry.questID)) then
            wrapped[#wrapped + 1] = { entry = entry, orig = i }
        end
    end
    table.sort(wrapped, function(a, b)
        local ea, eb = a.entry, b.entry
        local aHere, bHere = pickInCurrentZone(ea), pickInCurrentZone(eb)
        if aHere ~= bHere then
            return aHere
        end
        local aLast = pickIsElite(ea) and eliteGoesLast(ea.level)
        local bLast = pickIsElite(eb) and eliteGoesLast(eb.level)
        if aLast ~= bLast then
            return not aLast
        end
        local ka, kb = pickKindRank(ea), pickKindRank(eb)
        if ka ~= kb then
            return ka < kb
        end
        local xa, xb = tonumber(ea.xp) or 0, tonumber(eb.xp) or 0
        if xa ~= xb then
            return xa > xb
        end
        return a.orig < b.orig
    end)
    local out = {}
    for _, w in ipairs(wrapped) do
        out[#out + 1] = w.entry
    end
    return out
end

local function questPickEntry(index)
    local list = rankedQuestPickList()
    local e = list[index]
    if type(e) ~= "table" then
        return nil
    end
    return e
end

local function questPickDungeonKind(entry)
    if type(entry) ~= "table" then
        return nil
    end
    if entry.dungeon then
        return "Dungeon"
    end
    if entry.raid then
        return "Raid"
    end
    local qtype = string.lower(tostring(entry.type or entry.qtype or ""))
    if qtype == "dungeon" then
        return "Dungeon"
    end
    if qtype == "raid" then
        return "Raid"
    end
    local inst = tonumber(entry.instance_map or entry.instanceMap or entry.instance or 0)
    if inst and inst > 0 then
        return "Dungeon"
    end
    return nil
end

local function dungeonQuestsIncluded()
    return settingOn("includeDungeonQuests", INTEGRATION_DEFAULTS.includeDungeonQuests)
end

local function questPickSelectable(entry)
    if type(entry) ~= "table" then
        return false
    end
    if questPickDungeonKind(entry) and not dungeonQuestsIncluded() then
        return false
    end
    return true
end

local function paintQuestPickButtons()
    if not questPickFrame then
        return
    end
    for _, btn in ipairs(questPickButtons) do
        local e = btn.pickIndex and questPickEntry(btn.pickIndex)
        local on = e and questPickSelectable(e)
        if btn.Enable and btn.Disable then
            if on then
                btn:Enable()
            else
                btn:Disable()
            end
        end
        if e and on and btn.pickIndex == questPickSelected then
            btn:LockHighlight()
        else
            btn:UnlockHighlight()
        end
    end
end

local function routeQuestPick(entry)
    if type(entry) ~= "table" then
        return nil
    end
    if not questPickSelectable(entry) then
        print("|cff88ccffQuestmeister|r that is a dungeon or raid quest. Turn on Include dungeon and raid quests under Integrations to select it.")
        return nil
    end
    local title = entry.name or ("Quest " .. tostring(entry.questID or "?"))
    if type(entry.giver) == "string" and entry.giver ~= "" then
        title = title .. " - " .. entry.giver
    end
    if not settingOn("shortestPathIntegration", false) then
        print("|cff88ccffQuestmeister|r turn on Shortest Path Forever integration on the settings panel to route.")
        return nil
    end
    if not spfApi() then
        print("|cff88ccffQuestmeister|r Shortest Path Forever is not loaded, or it has no Navigate API.")
        return nil
    end
    local target = {
        map = entry.map or entry.uiMapID,
        x = entry.x,
        y = entry.y,
        title = title,
        kind = "quest",
    }
    local shownX, shownY = tonumber(entry.x) or 0, tonumber(entry.y) or 0
    local note = ""
    -- 0.3.4: a pick-list quest that is already in the log and ready to turn in
    -- routes to its turn-in, not its giver.
    local liveRow = liveQuestRow(entry.questID)
    if liveRow and questReadyForTurnIn(liveRow) then
        local ender = turnInStopFor(entry.questID, entry.name)
        if ender then
            target = ender
            shownX, shownY = (tonumber(ender.x) or 0) * 100, (tonumber(ender.y) or 0) * 100
            note = " (" .. tostring(ender.source) .. ")"
        end
    end
    local accepted = Questmeister.RouteTo(target)
    if accepted then
        print(string.format(
            "|cff88ccffQuestmeister|r routing to %s (%s) on map %s at %.1f, %.1f%s",
            title,
            tostring(entry.questID or "?"),
            tostring(target.map),
            shownX,
            shownY,
            note
        ))
    else
        print("|cff88ccffQuestmeister|r Shortest Path Forever did not accept that route. It refuses Navigate while you are in combat.")
    end
    return accepted
end

local function selectQuestPick(index, silent)
    local entry = questPickEntry(index)
    if not entry then
        if not silent then
            print("|cff88ccffQuestmeister|r no quest at that place on the pick list")
        end
        return nil
    end
    if not questPickSelectable(entry) then
        if not silent then
            print("|cff88ccffQuestmeister|r that is a dungeon or raid quest. Turn on Include dungeon and raid quests under Integrations to select it.")
        end
        paintQuestPickButtons()
        return nil
    end
    questPickSelected = index
    paintQuestPickButtons()
    return routeQuestPick(entry)
end

local function ensureQuestPickFrame()
    if questPickFrame then
        return questPickFrame
    end
    local f = CreateFrame("Frame", "QuestmeisterQuestPickFrame", UIParent)
    if QM.scaleFrame then
        QM.scaleFrame(f)
    end
    f:SetWidth(520)
    f:SetHeight(210)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 80)
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self)
        self:StartMoving()
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
    end)
    f:Hide()
    pcall(function()
        f:SetBackdrop({
            bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
            tile = true,
            tileSize = 32,
            edgeSize = 32,
            insets = { left = 8, right = 8, top = 8, bottom = 8 },
        })
        f:SetBackdropColor(0, 0, 0, 0.9)
    end)

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOP", f, "TOP", 0, -16)
    title:SetText("Questmeister  quests")
    f.title = title

    local sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    sub:SetPoint("TOP", title, "BOTTOM", 0, -4)
    sub:SetWidth(480)
    sub:SetText("Lakeshire picks. Current zone first, then non-elites before demoted elites, then XP / kill / skip. Elites stay listed. Reputation is not counted.")
    f.sub = sub

    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -4, -4)

    local hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("BOTTOM", f, "BOTTOM", 0, 14)
    hint:SetWidth(480)
    hint:SetText("/questmeister picks or list to hide. Click a row to select it and plot the route to the giver.")
    f.hint = hint

    questPickFrame = f
    return f
end

local function questPickButtonText(i, entry)
    local tags = ""
    if entry.skip or entry.kind == "collect" then
        tags = tags .. "  [Skip]"
    end
    local dkind = questPickDungeonKind(entry)
    if dkind then
        if dungeonQuestsIncluded() then
            tags = tags .. "  [" .. dkind .. "]"
            if type(entry.dungeonName) == "string" and entry.dungeonName ~= "" then
                tags = tags .. " " .. entry.dungeonName
            end
        else
            tags = tags .. "  [" .. dkind .. " off]"
        end
    elseif entry.kind == "kill" then
        tags = tags .. "  [Kill]"
    end
    if pickIsElite(entry) then
        tags = tags .. "  [ELITE]"
    end
    if pickNeedsGroup(entry) then
        tags = tags .. "  [Group]"
    else
        tags = tags .. "  [Solo]"
    end
    return string.format(
        "%d. %s  %s  L%s  %s XP%s",
        i,
        tostring(entry.questID or "?"),
        tostring(entry.name or "Quest"),
        tostring(entry.level or "?"),
        tostring(entry.xp or "?"),
        tags
    )
end

local function rebuildQuestPickButtons()
    local f = ensureQuestPickFrame()
    local list = rankedQuestPickList()
    local y = -52
    local shown = 0
    for i, entry in ipairs(list) do
        if type(entry) == "table" then
            shown = shown + 1
            local btn = questPickButtons[shown]
            if not btn then
                btn = CreateFrame("Button", "QuestmeisterQuestPick"..tostring(shown), f, "UIPanelButtonTemplate")
                btn:SetHeight(28)
                btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
                btn:SetScript("OnClick", function(self, mouseButton)
                    if mouseButton == "RightButton" then
                        local e = self.pickRec
                        if e and QM.OpenSuppressMenu then
                            QM.OpenSuppressMenu(e)
                        end
                        return
                    end
                    selectQuestPick(self.pickIndex)
                end)
                questPickButtons[shown] = btn
            end
            btn.pickIndex = i
            btn.pickRec = entry
            btn:ClearAllPoints()
            btn:SetPoint("TOPLEFT", f, "TOPLEFT", 20, y)
            btn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -20, y)
            btn:SetText(questPickButtonText(i, entry))
            btn:Show()
            y = y - 30
        end
    end
    for j = shown + 1, #questPickButtons do
        questPickButtons[j]:Hide()
        questPickButtons[j].pickIndex = nil
        questPickButtons[j].pickRec = nil
    end
    local height = math.max(140, 52 + shown * 30 + 36)
    f:SetHeight(height)
    if questPickSelected and not questPickSelectable(questPickEntry(questPickSelected)) then
        questPickSelected = nil
    end
    paintQuestPickButtons()
end

local function toggleQuestPickFrame(show)
    rebuildQuestPickButtons()
    local f = ensureQuestPickFrame()
    if show == true then
        f:Show()
    elseif show == false then
        f:Hide()
    elseif f:IsShown() then
        f:Hide()
    else
        f:Show()
    end
end

function Questmeister.QuestPickList()
    return questPickList()
end

function Questmeister.SetQuestPickList(list)
    local store = db()
    if type(list) ~= "table" then
        store.questPickList = nil
    else
        store.questPickList = list
    end
    questPickSelected = nil
    if questPickFrame then
        rebuildQuestPickButtons()
    end
end

function Questmeister.SelectQuestPick(index)
    return selectQuestPick(tonumber(index))
end

function Questmeister.ShowQuestPickList(show)
    toggleQuestPickFrame(show)
end

function Questmeister.RefreshQuestPickList()
    if questPickFrame then
        rebuildQuestPickButtons()
    end
end


-- Shared with the files after this one in the TOC (split plumbing, not an API).
QM.dungeonQuestsIncluded = dungeonQuestsIncluded
QM.eliteGoesLast = eliteGoesLast
QM.gearSafeForElites = gearSafeForElites
QM.playerLevelNow = playerLevelNow
QM.questPickList = questPickList
QM.selectQuestPick = selectQuestPick
QM.toggleQuestPickFrame = toggleQuestPickFrame
