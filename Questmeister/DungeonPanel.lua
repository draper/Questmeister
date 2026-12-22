-- Questmeister DungeonPanel.lua: draws the DUNGEONS group in Three Lanes (Questing lane, right under
-- ATTUNEMENTS) and the level-up notice above the Lodestar, and forwards the game events to QM.Dungeons.
-- State, text and data live in Dungeons.lua and DungeonData.lua; this file only builds frames.
-- Mockup: Questmeister Item 16 (approved). Three Lanes columns are 270 px wide, so the pickup row stacks
-- the title, the giver and town, and the travel note on three lines instead of the mockup's columns.
local _, QM = ...
local NAV = QM.NAV
local DG = QM.Dungeons
local T = NAV.TL

local UI = {}
DG.UI = UI

local VIOLET = { 0.647, 0.545, 1.0 }       -- #A58BFF
local BLUE = { 0.337, 0.706, 1.0 }         -- #56B4FF
local GREEN = { 0.278, 0.820, 0.549 }      -- #47D18C
local PLATE = { 0.043, 0.090, 0.188 }      -- #0B1730
local WELL = { 0.016, 0.031, 0.071 }       -- #040812
local RIM = { 0.529, 0.800, 1.0 }          -- #87CCFF
local TEXT = { 0.918, 0.965, 1.0 }         -- #EAF6FF
local SECOND = { 0.663, 0.753, 0.839 }     -- #A9C0D6
local MUTED = { 0.459, 0.565, 0.675 }      -- #7590AC
local CHECK = "|TInterface\\Buttons\\UI-CheckBox-Check:14:14:0:0:32:32:0:32:0:32:71:209:140|t"

UI.INDENT = 10     -- the DUNGEONS group sits this far right of the ATTUNEMENTS edge
UI.GROUP_H = 28
UI.SUB_H = 38
UI.SUB_H_SUMMARY = 50
UI.ROW_H = 48
UI.ROW_PITCH = 50
UI.PILL_W = 40
UI.DIM = 0.55      -- picked-up rows

local function hex(c, text)
    local function byte(v)
        return math.floor(v * 255 + 0.5)
    end
    return string.format("|cff%02x%02x%02x%s|r", byte(c[1]), byte(c[2]), byte(c[3]), text)
end

local function tex(r, name, layer)
    local t = r[name]
    if not t then
        t = r:CreateTexture(nil, layer or "ARTWORK")
        r[name] = t
    end
    return t
end

local function fs(r, name, size, col)
    local f = r[name]
    if not f then
        f = T.fs(r, "GameFontHighlightSmall", size, col[1], col[2], col[3])
        r[name] = f
    end
    return f
end

-- Puts a pooled row back to a plain row: called by NAV.TL.place when it reuses a dungeon row.
local function resetRow(r)
    r.dgReset = nil
    r:SetAlpha(1)
    for _, k in ipairs({ "dgTick", "dgNote", "dgCount", "dgBarBg", "dgBarFill", "dgGo" }) do
        if r[k] then
            r[k]:Hide()
        end
    end
    if r.title.SetWordWrap then
        r.title:SetWordWrap(false)
    end
    if r.title.SetMaxLines then
        r.title:SetMaxLines(1)
    end
    r.lvl:SetWidth(24)
    if r.lvl.text then
        pcall(r.lvl.text.SetFont, r.lvl.text, "Fonts\\FRIZQT__.TTF", 10, "")
    end
end

local function place(r, y, h, dx)
    T.place(r, y, h)
    r.dgReset = resetRow
    if dx and dx > 0 then
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", r:GetParent(), "TOPLEFT", dx, y)
        r:SetPoint("TOPRIGHT", r:GetParent(), "TOPRIGHT", 0, y)
    end
end

-- The DUNGEONS bar: violet rim, a violet-to-blue edge tick, chevron, label and the "N in range" badge.
function UI.paintGroupHead(r, c, y)
    place(r, y, UI.GROUP_H, UI.INDENT)
    T.bd(r, PLATE[1], PLATE[2], PLATE[3], 1, VIOLET[1], VIOLET[2], VIOLET[3], 0.55)
    r.lvl:Hide()
    local open = not c.closed
    T.open[DG.KEY] = open
    r.tlHeader, r.tlCurrent = DG.KEY, true
    local tick = tex(r, "dgTick")
    tick:SetColorTexture(VIOLET[1], VIOLET[2], VIOLET[3], 1)
    tick:ClearAllPoints()
    tick:SetPoint("LEFT", r, "LEFT", 4, 0)
    tick:SetSize(3, 14)
    tick:Show()
    pcall(r.title.SetFont, r.title, "Fonts\\FRIZQT__.TTF", 11, "")
    pcall(r.info.SetFont, r.info, "Fonts\\FRIZQT__.TTF", 11, "")
    r.title:ClearAllPoints()
    r.title:SetPoint("LEFT", r, "LEFT", 12, 0)
    r.title:SetPoint("RIGHT", r.info, "LEFT", -4, 0)
    r.title:SetText((open and T.OPEN or T.SHUT) .. " " .. hex(TEXT, "DUNGEONS"))
    r.info:SetJustifyH("RIGHT")
    r.info:SetTextColor(VIOLET[1], VIOLET[2], VIOLET[3])
    r.info:SetText(DG.badgeText(c))
    T.fitRow(r, false)
    r.tlTip = (open and "Click to close." or "Click to open.") .. "\nDungeons in your level range and the quests to pick up for them."
    return open
end

-- One dungeon: "Name · range" on line 1 (never wraps; WoW cuts it with "..." if the name is too long),
-- "X of Y picked up" on line 2, a progress pill on the right, and when collapsed a one-line summary.
function UI.paintSubHead(r, g, y, open)
    local summary = (not open) and DG.collapsedSummary(g) or nil
    place(r, y, summary and UI.SUB_H_SUMMARY or UI.SUB_H, UI.INDENT)
    if open then
        T.bd(r, PLATE[1], PLATE[2], PLATE[3], 1, RIM[1], RIM[2], RIM[3], 0.85)
    else
        T.bd(r, PLATE[1], PLATE[2], PLATE[3], 1, 0.22, 0.27, 0.32, 1)
    end
    r.lvl:Hide()
    local hk = DG.headerKey(g.key)
    T.open[hk] = open
    r.tlHeader, r.tlCurrent = hk, true
    pcall(r.title.SetFont, r.title, "Fonts\\FRIZQT__.TTF", 11, "")
    pcall(r.info.SetFont, r.info, "Fonts\\FRIZQT__.TTF", 10, "")
    r.title:ClearAllPoints()
    r.title:SetPoint("TOPLEFT", r, "TOPLEFT", 6, -6)
    r.title:SetPoint("TOPRIGHT", r, "TOPRIGHT", -(UI.PILL_W + 12), -6)
    r.title:SetJustifyV("TOP")
    if r.title.SetWordWrap then
        r.title:SetWordWrap(false)
    end
    if r.title.SetMaxLines then
        r.title:SetMaxLines(1)
    end
    r.title:SetText((open and T.OPEN or T.SHUT) .. " " .. DG.headerTitle(g, true))
    local count = fs(r, "dgCount", 10, SECOND)
    count:ClearAllPoints()
    count:SetPoint("TOPLEFT", r, "TOPLEFT", 24, -20)
    count:SetPoint("TOPRIGHT", r, "TOPRIGHT", -(UI.PILL_W + 12), -20)
    count:SetJustifyH("LEFT")
    count:SetTextColor(SECOND[1], SECOND[2], SECOND[3])
    count:SetText(DG.countText(g))
    count:Show()
    r.info:ClearAllPoints()
    r.info:SetPoint("TOPRIGHT", r, "TOPRIGHT", -6, -6)
    r.info:SetWidth(UI.PILL_W)
    r.info:SetJustifyH("RIGHT")
    r.info:SetTextColor(SECOND[1], SECOND[2], SECOND[3])
    r.info:SetText(DG.progressText(g))
    local bg = tex(r, "dgBarBg")
    bg:SetColorTexture(WELL[1], WELL[2], WELL[3], 1)
    bg:ClearAllPoints()
    bg:SetPoint("TOPRIGHT", r, "TOPRIGHT", -6, -21)
    bg:SetSize(UI.PILL_W, 4)
    bg:Show()
    local fill = tex(r, "dgBarFill", "OVERLAY")
    fill:SetColorTexture(GREEN[1], GREEN[2], GREEN[3], 1)
    fill:ClearAllPoints()
    fill:SetPoint("TOPLEFT", bg, "TOPLEFT", 0, 0)
    local w = g.total > 0 and math.floor(UI.PILL_W * g.picked / g.total + 0.5) or 0
    fill:SetSize(math.max(w, 1), 4)
    fill:SetShown(w > 0)
    local note = fs(r, "dgNote", 10, BLUE)
    note:ClearAllPoints()
    if summary then
        note:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 8, 6)
        note:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -6, 6)
        note:SetJustifyH("LEFT")
        note:SetTextColor(BLUE[1], BLUE[2], BLUE[3])
        note:SetText(summary)
        note:Show()
    else
        note:Hide()
    end
    r.tlTip = (open and "Click to collapse " or "Click to expand ") .. g.d.name .. "."
    return open
end

local function noteFor(row)
    if row.status == "picked" then
        return GREEN, "Picked up"
    elseif row.status == "early" then
        return MUTED, "Needs level " .. tostring(row.req)
    elseif row.status == "locked" then
        return MUTED, "Finish its earlier quest first"
    end
    return BLUE, row.travel
end

-- One pickup row: level chip, quest, giver and town, travel note. Picked-up rows stay listed and dim.
function UI.paintRow(r, row, g, y)
    place(r, y, UI.ROW_H, UI.INDENT)
    T.bd(r, WELL[1], WELL[2], WELL[3], 1, 0.20, 0.25, 0.31, 1)
    local picked = row.status == "picked"
    if not picked then
        r.questRow = { questID = row.qid, title = row.name, level = row.level, available = true, dungeon = g.key }
    end
    T.setLevel(r.lvl, row.level)
    r.lvl.text:SetText(row.chip)
    r.lvl.text:SetTextColor(BLUE[1], BLUE[2], BLUE[3])
    r.title:SetText((picked and (CHECK .. " ") or "") .. NAV.Mark(row.qid) .. tostring(row.name))
    r.info:SetText("")
    T.twoLineRow(r)
    r:SetHeight(UI.ROW_H)
    local dim = row.status == "early" or row.status == "locked"
    if dim then
        r.title:SetTextColor(SECOND[1], SECOND[2], SECOND[3])
    end
    r.title:SetPoint("RIGHT", r, "RIGHT", picked and -4 or -16, 0)
    r.info:SetTextColor(SECOND[1], SECOND[2], SECOND[3])
    r.info:SetText(tostring(row.giver) .. hex(MUTED, " " .. T.DOT .. " ") .. tostring(row.town))
    local col, text = noteFor(row)
    local note = fs(r, "dgNote", 10, col)
    note:ClearAllPoints()
    note:SetPoint("TOPLEFT", r.info, "BOTTOMLEFT", 0, -1)
    note:SetPoint("RIGHT", r, "RIGHT", -4, 0)
    note:SetJustifyH("LEFT")
    note:SetTextColor(col[1], col[2], col[3])
    note:SetText(text)
    note:Show()
    local go = fs(r, "dgGo", 14, MUTED)
    go:ClearAllPoints()
    go:SetPoint("RIGHT", r, "RIGHT", -5, 0)
    go:SetText(">")
    go:SetShown(not picked)
    if picked then
        r:SetAlpha(UI.DIM)
        r.tlTip = row.name .. "  (" .. g.d.name .. ")\nAlready picked up."
    else
        r.tlTip = row.name .. "  (" .. g.d.name .. ")\n" .. tostring(row.giver) .. ", " .. tostring(row.town) ..
            "\nClick: add to the trip and route to the giver. Right-click: details " .. T.DOT .. " Shift-click: hide"
    end
end

-- Draws the group at y in the Questing lane. Returns the new y, the new row number, and whether anything was drawn.
function T.paintDungeons(y, n)
    local c = DG.collect({})
    UI.rowY = {}
    if not c then
        return y, n, false
    end
    n = n + 1
    local h = T.row("quest", n)
    local open = UI.paintGroupHead(h, c, y)
    UI.rowY[DG.KEY] = y
    y = y - (UI.GROUP_H + 2)
    if not open then
        return y, n, true
    end
    for _, g in ipairs(c.groups) do
        local dOpen = not g.collapsed
        n = n + 1
        local sh = T.row("quest", n)
        UI.rowY[g.key] = y
        UI.paintSubHead(sh, g, y, dOpen)
        y = y - ((dOpen or not DG.collapsedSummary(g)) and UI.SUB_H or UI.SUB_H_SUMMARY) - 2
        if dOpen then
            for _, row in ipairs(g.rows) do
                n = n + 1
                local r = T.row("quest", n)
                UI.paintRow(r, row, g, y - 1)
                y = y - UI.ROW_PITCH
            end
        end
    end
    return y, n, true
end

-- After the lane is laid out: bring the dungeon named by Show into view.
function T.dgFinish()
    local key = UI.scrollKey
    UI.scrollKey = nil
    local lane = T.lanes and T.lanes.quest
    local top = key and UI.rowY and UI.rowY[key]
    if not (lane and lane.scroll and top) then
        return
    end
    local sf = lane.scroll
    local view = sf:GetHeight() or 0
    local ch = lane.content and lane.content:GetHeight() or 0
    local want = math.max(0, math.min(-top - 2, math.max(0, ch - view)))
    sf:SetVerticalScroll(want)
    T.syncThumb(lane)
end

-- Level-up notice ----------------------------------------------------------------------------------

UI.notices = {}   -- key -> frame
UI.shownOrder = {} -- keys in display order, bottom of the stack first

local function trackerFrame()
    local ls = QM.LS
    local f = ls and ls.frame
    if f and f.IsShown and f:IsShown() then
        return f
    end
    return nil
end

local function button(parent, label, primary)
    local b = CreateFrame("Button", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    b:SetHeight(34)
    b:RegisterForClicks("LeftButtonUp")
    if primary then
        T.bd(b, BLUE[1], BLUE[2], BLUE[3], 1, RIM[1], RIM[2], RIM[3], 1)
    else
        T.bd(b, WELL[1], WELL[2], WELL[3], 1, MUTED[1], MUTED[2], MUTED[3], 0.8)
    end
    local t = T.fs(b, "GameFontNormal", 12, 1, 1, 1)
    t:SetPoint("CENTER", b, "CENTER", 0, 0)
    t:SetJustifyH("CENTER")
    if primary then
        t:SetTextColor(0.016, 0.063, 0.122)
    else
        t:SetTextColor(SECOND[1], SECOND[2], SECOND[3])
    end
    t:SetText(label)
    b.label = t
    return b
end

local function buildNotice()
    local f = CreateFrame("Frame", nil, UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    if QM.scaleFrame then
        QM.scaleFrame(f)
    end
    f:SetWidth(QM.LS and QM.LS.W or 256)
    f:SetHeight(DG.NOTICE_H)
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:EnableKeyboard(false)
    f:Hide()
    if QM.ApplyNeonChrome then
        QM.ApplyNeonChrome(f, { fill = "solid", state = "idle" })
    end
    T.bd(f, PLATE[1], PLATE[2], PLATE[3], 0.96, RIM[1], RIM[2], RIM[3], 1)
    f.dot = f:CreateTexture(nil, "OVERLAY")
    f.dot:SetColorTexture(RIM[1], RIM[2], RIM[3], 1)
    f.dot:SetSize(6, 6)
    f.dot:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -17)
    f.eyebrow = T.fs(f, "GameFontNormalSmall", 10, BLUE[1], BLUE[2], BLUE[3])
    f.eyebrow:SetPoint("LEFT", f.dot, "RIGHT", 6, 0)
    f.eyebrow:SetPoint("RIGHT", f, "RIGHT", -16, 0)
    f.message = T.fs(f, "GameFontNormal", 13, TEXT[1], TEXT[2], TEXT[3])
    f.message:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -34)
    f.message:SetPoint("TOPRIGHT", f, "TOPRIGHT", -16, -34)
    f.message:SetJustifyV("TOP")
    if f.message.SetWordWrap then
        f.message:SetWordWrap(true)
    end
    if f.message.SetMaxLines then
        f.message:SetMaxLines(2)
    end
    f.show = button(f, "Show", true)
    f.later = button(f, "Later", false)
    f.show:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16, 14)
    f.show:SetWidth(117)
    f.later:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -16, 14)
    f.later:SetWidth(97)
    f.show:SetScript("OnClick", function()
        UI.show(f.key)
    end)
    f.later:SetScript("OnClick", function()
        UI.later(f.key)
    end)
    return f
end

local function screenMetrics()
    local top = UIParent and UIParent.GetHeight and UIParent:GetHeight() or nil
    return top
end

-- Anchors every visible notice: directly above the tracker (same width, same right edge, 8 px gap) and stacking
-- upward; when that would reach the top fifth of the screen the stack hangs below the tracker instead.
function UI.layout()
    local tracker = trackerFrame()
    local count = #UI.shownOrder
    if count == 0 then
        return nil
    end
    local mode = "free"
    if tracker then
        if not UI.hooked and tracker.HookScript then
            UI.hooked = true
            tracker:HookScript("OnShow", function() UI.layout() end)
            tracker:HookScript("OnHide", function() UI.layout() end)
        end
        mode = "above"
        local tTop = tracker.GetTop and tracker:GetTop()
        local scale = (tracker.GetEffectiveScale and tracker:GetEffectiveScale() or 1) / ((UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()) or 1)
        if type(tTop) == "number" then
            mode = DG.placement(tTop * scale, screenMetrics(), count)
            if mode == "free" then
                mode = "above"
            end
        end
    end
    local prev
    for i, key in ipairs(UI.shownOrder) do
        local f = UI.notices[key]
        f:ClearAllPoints()
        f:SetWidth(tracker and tracker:GetWidth() or (QM.LS and QM.LS.W or 256))
        if mode == "above" then
            if prev then
                f:SetPoint("BOTTOMRIGHT", prev, "TOPRIGHT", 0, DG.GAP)
            else
                f:SetPoint("BOTTOMRIGHT", tracker, "TOPRIGHT", 0, DG.GAP)
            end
        elseif mode == "below" then
            if prev then
                f:SetPoint("TOPRIGHT", prev, "BOTTOMRIGHT", 0, -DG.GAP)
            else
                f:SetPoint("TOPRIGHT", tracker, "BOTTOMRIGHT", 0, -DG.GAP)
            end
        else
            if prev then
                f:SetPoint("BOTTOMRIGHT", prev, "TOPRIGHT", 0, DG.GAP)
            else
                f:SetPoint("BOTTOMRIGHT", UIParent, "RIGHT", -24, -80)
            end
        end
        prev = f
    end
    UI.mode = mode
    return mode
end

function UI.paintNotice(n)
    local f = UI.notices[n.key]
    if not f then
        f = buildNotice()
        UI.notices[n.key] = f
    end
    f.key = n.key
    f.eyebrow:SetText(n.eyebrow)
    f.message:SetText(hex(VIOLET, n.name) .. n.text:sub(#n.name + 1))
    return f
end

function UI.hideAll()
    for _, f in pairs(UI.notices) do
        f:Hide()
    end
end

-- Shows every active notice out of combat, in order; the oldest sits next to the tracker.
function UI.refresh()
    local want = {}
    for _, n in ipairs(DG.active) do
        want[n.key] = n
    end
    local order = {}
    for _, key in ipairs(UI.shownOrder) do
        if want[key] then
            order[#order + 1] = key
            want[key] = nil
        end
    end
    for _, n in ipairs(DG.active) do
        if want[n.key] then
            order[#order + 1] = n.key
            want[n.key] = nil
        end
    end
    UI.shownOrder = order
    local activeByKey = {}
    for _, n in ipairs(DG.active) do
        activeByKey[n.key] = n
    end
    for key, f in pairs(UI.notices) do
        if not activeByKey[key] then
            f:Hide()
        end
    end
    if DG.inCombat() then
        UI.hideAll()
        return
    end
    for _, key in ipairs(order) do
        UI.paintNotice(activeByKey[key]):Show()
    end
    UI.layout()
end

-- Show: opens Questmeister at DUNGEONS, that dungeon's sub-header expanded, and closes the notice.
function UI.show(key)
    local r = DG.show(key)
    if not r then
        return false
    end
    UI.scrollKey = key
    if T.toggle then
        T.toggle(true)
    end
    UI.refresh()
    return true
end

-- Later: closes the notice; the dungeon does not come back for this character.
function UI.later(key)
    DG.later(key)
    UI.refresh()
    return true
end

-- Events -------------------------------------------------------------------------------------------

local repaintQueued = false

local repaintPanel = false

local function repaintLanes(panel)
    repaintPanel = repaintPanel or panel
    if repaintQueued then
        return
    end
    repaintQueued = true
    local function run()
        local paint = repaintPanel
        repaintQueued, repaintPanel = false, false
        DG.prune()
        UI.refresh()
        if paint and T.frame and T.frame:IsShown() then
            T.paint()
        end
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(0.5, run)
    else
        run()
    end
end

function UI.onEvent(event, arg1)
    if event == "PLAYER_REGEN_DISABLED" then
        UI.hideAll()
        return
    elseif event == "PLAYER_LEVEL_UP" or event == "PLAYER_REGEN_ENABLED" or event == "PLAYER_ENTERING_WORLD" then
        DG.handleEvent(event, arg1)
        UI.refresh()
        if event == "PLAYER_LEVEL_UP" then
            repaintLanes(true)
        end
        return
    end
    -- quest log changes: the log event fires constantly, so it only refreshes the notices
    repaintLanes(event ~= "QUEST_LOG_UPDATE")
end

UI.events = CreateFrame("Frame", "QuestmeisterDungeonEvents")
for _, e in ipairs({ "PLAYER_LEVEL_UP", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "PLAYER_ENTERING_WORLD",
    "QUEST_LOG_UPDATE", "QUEST_ACCEPTED", "QUEST_TURNED_IN", "QUEST_REMOVED" }) do
    pcall(UI.events.RegisterEvent, UI.events, e)
end
UI.events:SetScript("OnEvent", function(_, event, arg1)
    local ok, err = pcall(UI.onEvent, event, arg1)
    if not ok and QM.log then
        QM.log("dungeons event error: " .. tostring(err))
    end
end)
DG.onNotice = UI.refresh
