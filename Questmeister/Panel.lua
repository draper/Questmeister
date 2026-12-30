-- Questmeister Panel.lua.
local _, QM = ...
local NAV, QUESTLOG_BUTTON_CAP, ZF, currentZoneCandidates, db, eliteQuestsShown = QM.NAV, QM.QUESTLOG_BUTTON_CAP, QM.ZF, QM.currentZoneCandidates, QM.db, QM.eliteQuestsShown
local log, questLogButtons, questLogHeaders, questLogNotes, questLogPickByID, questLogRowText = QM.log, QM.questLogButtons, QM.questLogHeaders, QM.questLogNotes, QM.questLogPickByID, QM.questLogRowText
local questRowIsElite, rankQuestZones, readLiveQuestLog, routeQuestLogRow, sortRowsElitesLast = QM.questRowIsElite, QM.rankQuestZones, QM.readLiveQuestLog, QM.routeQuestLogRow, QM.sortRowsElitesLast

-- Panel state (moved here from the quest log helpers in the split so every writer is in this file).
local questLogFrame
local questLogSelectedID = nil
local questLogRefreshQueued = false

-- Navigation sets the highlighted quest through this (split: one writer per file).
local function setQuestLogSelectedID(v)
    questLogSelectedID = v
end

-- Filter elites when they are hidden, then rank zones by what is shown.
-- Current zone stays first even if hiding elites leaves it empty. Other
-- zones that become empty are omitted. When elites are shown, they sort
-- last within each zone. Returns groups, label, shown count, hidden count,
-- whether elites are shown, pick map, and the unfiltered quest count.
local function prepareQuestLogGroups()
    local allRows = readLiveQuestLog()
    local pickByID = questLogPickByID()
    local showElites = eliteQuestsShown()
    local hidden = 0
    local visible = {}
    local SUP = QM.SUPPRESS
    local readyFn = QM.questReadyForTurnIn
    for _, row in ipairs(allRows) do
        -- 0.2.6.1: a suppressed quest never reaches the lists. A ready turn-in stays, so a
        -- finished quest is never lost.
        if SUP and SUP.is(row.questID) and not (readyFn and readyFn(row)) then
            -- skipped
        elseif questRowIsElite(row, pickByID) then
            if showElites then
                visible[#visible + 1] = row
            else
                hidden = hidden + 1
            end
        else
            visible[#visible + 1] = row
        end
    end
    local candidates, label = currentZoneCandidates()
    local groups = rankQuestZones(visible, candidates, label)
    if showElites then
        for _, g in ipairs(groups) do
            g.rows = sortRowsElitesLast(g.rows, pickByID)
        end
    end
    -- Zone Feed (0.4.0): ranked quests to pick up, added to the zone groups.
    local feedOk, feedAdded, feedHidden, feedResult, feedTurn = pcall(ZF.zoneFeedMergeGroups, groups, allRows, showElites, candidates)
    if not feedOk then
        log("Zone Feed error: " .. tostring(feedAdded))
        feedResult = { status = "error", message = "Zone Feed hit an error (" .. tostring(feedAdded) .. "). Your quest log still shows." }
        feedAdded, feedHidden, feedTurn = 0, 0, 0
    end
    return groups, label, #visible, hidden, showElites, pickByID, #allRows, feedAdded or 0, feedHidden or 0, feedResult, feedTurn or 0
end
ZF.prepareGroups = prepareQuestLogGroups

-- Returns { { text, header }, ... }, the label of the current zone, shown
-- count, and hidden-elite count.
local function buildQuestLogLines()
    local groups, label, shown, hidden, showElites, pickByID, _all, feedAdded, feedHidden, feedResult = prepareQuestLogGroups()
    local lines = {}
    for _, g in ipairs(groups) do
        local head = string.format("%s  %s", tostring(g.zone), ZF.zoneFeedHeaderCounts(g))
        if g.current then
            head = head .. "  - current zone"
        end
        lines[#lines + 1] = { text = head, header = true }
        if (g.empty or (g.logCount or #g.rows) == 0) and not g.feedOnly then
            lines[#lines + 1] = { text = "    no quests in the log for this zone" }
        end
        for _, row in ipairs(g.rows) do
            lines[#lines + 1] = { text = "    " .. questLogRowText(row, pickByID) }
        end
        if g.recs and #g.recs > 0 then
            lines[#lines + 1] = { text = "    Zone Feed, best first:" }
            for i, rec in ipairs(g.recs) do
                lines[#lines + 1] = { text = "    " .. ZF.zoneFeedRowText(rec, i) }
            end
        end
    end
    if feedResult and feedResult.status ~= "ok" and feedResult.message then
        lines[#lines + 1] = { text = "Zone Feed: " .. tostring(feedResult.message) }
    end
    return lines, label, shown, hidden, showElites, feedAdded or 0, feedHidden or 0
end

local function printQuestZoneLog()
    local lines, label, shown, hidden, showElites, feedAdded, feedHidden = buildQuestLogLines()
    local extra = ""
    if hidden > 0 then
        extra = string.format(", %d elites hidden", hidden)
    elseif showElites then
        extra = ", elites shown last in each zone"
    end
    if feedAdded and feedAdded > 0 then
        extra = extra .. string.format(", %d Zone Feed picks", feedAdded)
    end
    if feedHidden and feedHidden > 0 then
        extra = extra .. string.format(" (%d elite picks hidden)", feedHidden)
    end
    print(string.format("|cff88ccffQuestmeister|r quest log by zone: %d quests, current zone %s%s", shown, tostring(label or "unknown"), extra))
    for _, line in ipairs(lines) do
        if line.header then
            print("|cffffd100" .. line.text .. "|r")
        else
            print(line.text)
        end
    end
end

local setEliteQuestsShown
local paintQuestLogFrame

setEliteQuestsShown = function(on)
    db().settings.showEliteQuests = on and true or false
    if questLogFrame and questLogFrame.elitesCheck then
        questLogFrame.elitesCheck:SetChecked(on and true or false)
    end
    if NAV.SyncElite then
        NAV.SyncElite(on)
    end
    -- RefreshQuestLog is defined later in this file and, when Twinmap is loaded,
    -- is wrapped so the second-screen panel rebuilds with the new elite setting.
    if Questmeister and type(Questmeister.RefreshQuestLog) == "function" then
        Questmeister.RefreshQuestLog()
    else
        if questLogFrame and questLogFrame:IsShown() and paintQuestLogFrame then
            paintQuestLogFrame()
        end
        if NAV.TL and NAV.TL.shown() then
            NAV.TL.paint()
        end
    end
end

local function ensureQuestLogFrame()
    if questLogFrame then
        return questLogFrame
    end
    local f = CreateFrame("Frame", "QuestmeisterQuestLogFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    if QM.scaleFrame then
        QM.scaleFrame(f)
    end
    f:SetWidth(640)
    f:SetHeight(200)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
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
        f:SetBackdropColor(0, 0, 0, 0.85)
        f:SetBackdropBorderColor(0.90, 0.76, 0.36, 1) -- Forever trim #E6C35C
    end)

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOP", f, "TOP", 0, -16)
    pcall(title.SetFont, title, "Fonts\\FRIZQT__.TTF", 16, "")
    title:SetTextColor(1, 0.82, 0) -- #FFD100
    title:SetText("Questmeister  |cff88ccffquest log and Zone Feed|r")
    f.title = title

    local sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    sub:SetPoint("TOP", title, "BOTTOM", 0, -4)
    sub:SetWidth(600)
    f.sub = sub

    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -4, -4)

    local elitesCheck = CreateFrame("CheckButton", "QuestmeisterQuestLogElitesCheck", f, "UICheckButtonTemplate")
    elitesCheck:SetWidth(24)
    elitesCheck:SetHeight(24)
    elitesCheck:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -48)
    local elitesLabel = elitesCheck.Text or f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    if not elitesCheck.Text then
        elitesLabel:SetPoint("LEFT", elitesCheck, "RIGHT", 4, 0)
    end
    elitesLabel:SetText("Show elite quests")
    elitesCheck:SetScript("OnClick", function(self)
        setEliteQuestsShown(self:GetChecked() and true or false)
    end)
    f.elitesCheck = elitesCheck
    f.elitesLabel = elitesLabel

    local hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("BOTTOM", f, "BOTTOM", 0, 14)
    hint:SetWidth(600)
    hint:SetText("Click quests to build one trip: the last one clicked goes first, the rest follow by travel. Click the first stop again or right-click to remove. Boxes on turn-ins count XP for the strip only. /questmeister trip, strip, options.")
    f.hint = hint

    f:SetScript("OnShow", function()
        Questmeister.RefreshQuestLog()
    end)

    questLogFrame = f
    return f
end

local function questLogHeaderText(g)
    local head = string.format("%s  |cff88ccff%s|r", tostring(g.zone), ZF.zoneFeedHeaderCounts(g))
    if g.current then
        head = head .. "  - current zone"
    end
    return head
end

-- Click highlights the row and routes natively.
-- routes to the quest giver. No route is invented if no verified giver (or
-- fallback objective/turn-in) location exists.
local function clickQuestLogButton(self, mouseButton)
    local row = self.questRow
    if type(row) ~= "table" then
        return
    end
    -- 0.2.6.1: right-click opens the Suppress menu (Remove from trip is on it).
    if mouseButton == "RightButton" and QM.OpenSuppressMenu and not row.turnin and row.questID then
        if QM.OpenSuppressMenu(row) then
            return
        end
    end
    if NAV.OnRowClick then
        local okNav, handled = pcall(NAV.OnRowClick, self, mouseButton)
        if not okNav then
            log("trip click error: " .. tostring(handled))
        elseif handled then
            return
        end
    end
    if mouseButton == "RightButton" then
        return
    end
    questLogSelectedID = row.questID
    for _, btn in ipairs(questLogButtons) do
        if btn:IsShown() and btn.questRow and btn.questRow.questID == questLogSelectedID then
            btn:LockHighlight()
        else
            btn:UnlockHighlight()
        end
    end
    if row.available then
        ZF.routeZoneFeedRow(row)
        return
    end
    if row.turnin and row.row then
        routeQuestLogRow(row.row) -- ready turn-in: the existing quest log turn-in route
        return
    end
    routeQuestLogRow(row)
end

-- 0.2.7.4 (FR-2): the quest log rows. Shift + left click shows the quest's full text (Lanes.lua,
-- NAV.TL.shiftText); every other click is clickQuestLogButton, unchanged.
local function panelRowClick(self, mouseButton)
    local T = NAV.TL
    if T and T.rightDetails and T.rightDetails(mouseButton, self.questRow) then
        return
    end
    if T and T.shiftLink and T.shiftLink(mouseButton, self.questRow) then
        return
    end
    if QM.GuideMe and QM.GuideMe.onRowClick(mouseButton, self.questRow) then
        return
    end
    if T and T.shiftHide then
        local row = self.questRow
        if T.shiftHide(mouseButton, row, not (type(row) == "table" and row.turnin)) then
            return
        end
    end
    return clickQuestLogButton(self, mouseButton)
end

paintQuestLogFrame = function()
    if not questLogFrame then
        return
    end
    local f = questLogFrame
    local groups, label, shown, hidden, showElites, pickByID, _all, feedAdded, feedHidden, feedResult, feedTurn = prepareQuestLogGroups()
    feedAdded = feedAdded or 0
    feedTurn = feedTurn or 0
    if f.elitesCheck then
        f.elitesCheck:SetChecked(showElites and true or false)
    end
    if f.elitesLabel then
        f.elitesLabel:SetText(string.format("Show elite quests (%s, %d hidden)", showElites and "on" or "off", (hidden or 0) + (feedHidden or 0)))
    end
    local capNote = ""
    if shown + feedAdded > QUESTLOG_BUTTON_CAP then
        capNote = string.format(" Showing %d of %d rows (cap %d).", QUESTLOG_BUTTON_CAP, shown + feedAdded, QUESTLOG_BUTTON_CAP)
    end
    local feedNote = ""
    if feedResult and feedResult.status == "ok" then
        local goalText = "XP"
        if feedResult.goal == "rep" then
            goalText = tostring(ZF.zoneFeedFactionName(feedResult.goalFaction)) .. " rep"
        end
        feedNote = string.format(" Zone Feed: %d to turn in, %d to pick up, hunting %s.", feedTurn, feedAdded, goalText)
        if (feedHidden or 0) > 0 then
            feedNote = feedNote .. string.format(" %d elite picks hidden.", feedHidden)
        end
    elseif feedResult and feedResult.message then
        feedNote = " Zone Feed: " .. tostring(feedResult.message)
    end
    local hiddenNote = ""
    if hidden > 0 then
        hiddenNote = string.format(" %d elites hidden.", hidden)
    elseif showElites then
        hiddenNote = " Elite quests shown, listed last in each zone."
    end
    f.sub:SetText(string.format("%d quests. Current zone: %s. Zones ranked: current first, then by quest count, ties A to Z.%s%s%s", shown, tostring(label or "unknown"), hiddenNote, feedNote, capNote))

    local y = -76
    local headerCount = 0
    local noteCount = 0
    local usedButtons = 0
    local stoppedEarly = false

    local function nextHeader()
        headerCount = headerCount + 1
        local fs = questLogHeaders[headerCount]
        if not fs then
            fs = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
            fs:SetJustifyH("LEFT")
            questLogHeaders[headerCount] = fs
        end
        fs:SetFontObject(GameFontNormalLarge)
        return fs
    end

    local function nextNote()
        noteCount = noteCount + 1
        local fs = questLogNotes[noteCount]
        if not fs then
            fs = f:CreateFontString(nil, "OVERLAY", "GameFontDisable")
            fs:SetJustifyH("LEFT")
            questLogNotes[noteCount] = fs
        end
        return fs
    end

    local function feedButton(rec, rank)
        usedButtons = usedButtons + 1
        local btn = questLogButtons[usedButtons]
        if not btn then
            btn = CreateFrame("Button", "QuestmeisterQuestLogBtn"..tostring(usedButtons), f, "UIPanelButtonTemplate")
            btn:SetHeight(28)
            btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
            btn:SetScript("OnClick", panelRowClick)
            questLogButtons[usedButtons] = btn
        end
        if not btn.zfTitle then
            -- Own text lines so nothing hangs outside the row: the title line is
            -- clipped to the button, the reason sits on a second, smaller line.
            local t = btn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            t:SetJustifyH("LEFT")
            if t.SetWordWrap then
                t:SetWordWrap(false)
            end
            t:SetPoint("TOPLEFT", btn, "TOPLEFT", 12, -6)
            t:SetPoint("TOPRIGHT", btn, "TOPRIGHT", -12, -6)
            local r = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            r:SetJustifyH("LEFT")
            if r.SetWordWrap then
                r:SetWordWrap(false)
            end
            r:SetPoint("TOPLEFT", btn, "TOPLEFT", 12, -22)
            r:SetPoint("TOPRIGHT", btn, "TOPRIGHT", -12, -22)
            btn.zfTitle, btn.zfReason = t, r
            btn:SetScript("OnEnter", function(self)
                if self.zfFull and GameTooltip then
                    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                    GameTooltip:SetText(self.zfFull, 1, 1, 1, 1, true)
                    GameTooltip:Show()
                end
            end)
            btn:SetScript("OnLeave", function()
                if GameTooltip then
                    GameTooltip:Hide()
                end
            end)
        end
        btn.questRow = rec
        btn:SetHeight(38)
        btn:ClearAllPoints()
        btn:SetPoint("TOPLEFT", f, "TOPLEFT", 40, y)
        btn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -20, y)
        btn:SetText("")
        local head, reason = ZF.zoneFeedRowParts(rec, rank, 36)
        btn.zfTitle:SetText(NAV.Mark(rec.questID) .. head)
        btn.zfReason:SetText(ZF.truncate(reason, 95))
        btn.zfTitle:Show()
        btn.zfReason:Show()
        local fullHead, fullReason = ZF.zoneFeedRowParts(rec, rank, nil)
        btn.zfFull = fullHead .. "\n" .. fullReason
        if QM.QuestNotes and QM.QuestNotes.Has(rec.questID) and not rec.turnin then
            local qn = QM.QuestNotes.Get(rec.questID, "pick")
            if qn then
                btn.zfFull = btn.zfFull .. "\n\n" .. QM.QuestNotes.Full(qn)
            end
        end
        btn:Show()
        if rec.questID == questLogSelectedID then
            btn:LockHighlight()
        else
            btn:UnlockHighlight()
        end
        y = y - 42
    end

    for _, g in ipairs(groups) do
        if usedButtons >= QUESTLOG_BUTTON_CAP and not (g.empty or #g.rows == 0) then
            stoppedEarly = true
            break
        end
        local hs = nextHeader()
        hs:ClearAllPoints()
        hs:SetPoint("TOPLEFT", f, "TOPLEFT", 22, y)
        hs:SetWidth(596)
        hs:SetText(questLogHeaderText(g))
        hs:Show()
        y = y - 22

        local emptyLog = g.empty or (g.logCount or #g.rows) == 0
        if emptyLog and g.feedOnly then
            -- Zone Feed only: no log rows for this zone, recommendations below.
        elseif emptyLog then
            local ns = nextNote()
            ns:ClearAllPoints()
            ns:SetPoint("TOPLEFT", f, "TOPLEFT", 40, y)
            ns:SetWidth(578)
            ns:SetText("no quests in the log for this zone")
            ns:Show()
            y = y - 18
        else
            for _, row in ipairs(g.rows) do
                if usedButtons >= QUESTLOG_BUTTON_CAP then
                    stoppedEarly = true
                    break
                end
                usedButtons = usedButtons + 1
                local btn = questLogButtons[usedButtons]
                if not btn then
                    btn = CreateFrame("Button", "QuestmeisterQuestLogBtn"..tostring(usedButtons), f, "UIPanelButtonTemplate")
                    btn:SetHeight(28)
                    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
                    btn:SetScript("OnClick", panelRowClick)
                    questLogButtons[usedButtons] = btn
                end
                btn.questRow = row
                btn:SetHeight(28)
                if btn.zfTitle then
                    btn.zfTitle:Hide()
                    btn.zfReason:Hide()
                end
                btn.zfFull = nil
                btn:ClearAllPoints()
                btn:SetPoint("TOPLEFT", f, "TOPLEFT", 40, y)
                btn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -20, y)
                btn:SetText(NAV.Mark(row.questID) .. questLogRowText(row, pickByID))
                btn:Show()
                if row.questID == questLogSelectedID then
                    btn:LockHighlight()
                else
                    btn:UnlockHighlight()
                end
                y = y - 30
            end
            if stoppedEarly then
                break
            end
        end
        if g.recs and #g.recs > 0 and not stoppedEarly then
            local ns = nextNote()
            ns:ClearAllPoints()
            ns:SetPoint("TOPLEFT", f, "TOPLEFT", 40, y)
            ns:SetWidth(578)
            ns:SetText("|cff88ccffZone Feed|r |cffffd100best first: turn-ins, then pickups|r")
            ns:Show()
            y = y - 18
            for rank, rec in ipairs(g.recs) do
                if usedButtons >= QUESTLOG_BUTTON_CAP then
                    stoppedEarly = true
                    break
                end
                feedButton(rec, rank)
            end
            if stoppedEarly then
                break
            end
        end
    end

    if stoppedEarly then
        local leftover = shown + feedAdded - usedButtons
        local ns = nextNote()
        ns:ClearAllPoints()
        ns:SetPoint("TOPLEFT", f, "TOPLEFT", 22, y)
        ns:SetWidth(596)
        ns:SetText(string.format("... %d more rows not shown (cap %d buttons)", leftover, QUESTLOG_BUTTON_CAP))
        ns:Show()
        y = y - 18
    end

    for h = headerCount + 1, #questLogHeaders do
        questLogHeaders[h]:Hide()
    end
    for b = usedButtons + 1, #questLogButtons do
        questLogButtons[b]:Hide()
        questLogButtons[b].questRow = nil
        questLogButtons[b]:UnlockHighlight()
    end
    for n = noteCount + 1, #questLogNotes do
        questLogNotes[n]:Hide()
    end
    f:SetHeight(math.max(140, (-y) + 36))
    if NAV.AfterPaint then
        local okNav, err = pcall(NAV.AfterPaint, f, usedButtons)
        if not okNav then
            log("strip paint error: " .. tostring(err))
        end
    end
end

-- 0.6.0: the Three Lanes panel replaces the single list as the main quest panel.
-- The old list stays on /questmeister quests old.
local function toggleQuestLogFrame(show)
    if NAV.TL and not NAV.TL.oldList then
        return NAV.TL.toggle(show)
    end
    local f = ensureQuestLogFrame()
    if show == true then
        f:Show()
    elseif show == false then
        f:Hide()
    elseif f:IsShown() then
        f:Hide()
    else
        f:Show()
    end
    if f:IsShown() then
        paintQuestLogFrame()
    end
end

function Questmeister.RefreshQuestLog()
    if questLogFrame and questLogFrame:IsShown() then
        paintQuestLogFrame()
    end
    if NAV.TL and NAV.TL.shown() then
        NAV.TL.paint()
    end
end

-- The 0.5.0 single list, kept for /questmeister quests old.
function Questmeister.ShowOldQuestList(show)
    NAV.TL.oldList = true
    local ok, err = pcall(toggleQuestLogFrame, show)
    NAV.TL.oldList = false
    if not ok then
        log("old list error: " .. tostring(err))
    end
end

function Questmeister.ShowQuestLog(show)
    toggleQuestLogFrame(show)
end

function Questmeister.PrintQuestLog()
    printQuestZoneLog()
end

-- rows: { { zone, ... } }, candidates: lowercase zone keys, label: name.
function Questmeister.RankQuestZones(rows, candidates, label)
    return rankQuestZones(rows, candidates, label)
end


-- Repaint the panel (only while it is showing) on zone change and quest log
-- change. Own frame, so the snapshot event handler above is untouched.
local function queueQuestLogRefresh()
    if not ((questLogFrame and questLogFrame:IsShown()) or (NAV.TL and NAV.TL.shown())) then
        return
    end
    if questLogRefreshQueued then
        return
    end
    if C_Timer and C_Timer.After then
        questLogRefreshQueued = true
        C_Timer.After(0.3, function()
            questLogRefreshQueued = false
            Questmeister.RefreshQuestLog()
        end)
    else
        Questmeister.RefreshQuestLog()
    end
end

local questLogEvents = CreateFrame("Frame")
for _, eventName in ipairs({
    "PLAYER_ENTERING_WORLD",
    "ZONE_CHANGED",
    "ZONE_CHANGED_NEW_AREA",
    "QUEST_LOG_UPDATE",
    "QUEST_ACCEPTED",
    "QUEST_REMOVED",
    "QUEST_TURNED_IN",
}) do
    pcall(questLogEvents.RegisterEvent, questLogEvents, eventName)
end
questLogEvents:SetScript("OnEvent", function()
    queueQuestLogRefresh()
end)


-- Shared with the files after this one in the TOC (split plumbing, not an API).
QM.clickQuestLogButton = clickQuestLogButton
QM.panelRowClick = panelRowClick
QM.prepareQuestLogGroups = prepareQuestLogGroups
QM.printQuestZoneLog = printQuestZoneLog
QM.setEliteQuestsShown = setEliteQuestsShown
QM.setQuestLogSelectedID = setQuestLogSelectedID
QM.toggleQuestLogFrame = toggleQuestLogFrame
