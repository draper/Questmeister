-- Questmeister DungeonPanel.lua: draws the collapsible DUNGEONS group across Three Lanes (Pick Up,
-- Questing, and Turn In) and the level-up notice above the Lodestar, and forwards game events to QM.Dungeons.
-- State, text and data live in Dungeons.lua and DungeonData.lua; this file only builds frames.
local _, QM = ...
local NAV = QM.NAV
local DG = QM.Dungeons
local T = NAV.TL

local UI = {}
DG.UI = UI

local VIOLET = { 0.647, 0.545, 1.0 }       -- #A58BFF
local BLUE = { 0.337, 0.706, 1.0 }         -- #56B4FF
local GREEN = { 0.278, 0.820, 0.549 }      -- #47D18C
local LANE_ACCENT = {
    pick = BLUE,
    quest = VIOLET,
    turn = GREEN,
}
local PLATE = { 0.043, 0.090, 0.188 }      -- #0B1730
local WELL = { 0.016, 0.031, 0.071 }       -- #040812
local RIM = { 0.529, 0.800, 1.0 }          -- #87CCFF
local TEXT = { 0.918, 0.965, 1.0 }         -- #EAF6FF
local SECOND = { 0.663, 0.753, 0.839 }     -- #A9C0D6
local MUTED = { 0.459, 0.565, 0.675 }      -- #7590AC
local CHECK = "|TInterface\\Buttons\\UI-CheckBox-Check:14:14:0:0:32:32:0:32:0:32:71:209:140|t"

UI.INDENT = 0      -- root-level group sits flush left with zone headers across all three lanes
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

-- The DUNGEONS bar: triad-tinted rim, edge tick, chevron, label and lane badge.
function UI.paintGroupHead(r, c, y, lane)
    lane = lane or (c and c.lane) or "quest"
    local accent = LANE_ACCENT[lane] or VIOLET
    local hk = DG.laneKey(lane)
    place(r, y, UI.GROUP_H, UI.INDENT)
    T.bd(r, PLATE[1], PLATE[2], PLATE[3], 1, accent[1], accent[2], accent[3], 0.55)
    r.lvl:Hide()
    local open = not c.closed
    T.open[hk] = open
    r.tlHeader, r.tlCurrent = hk, true
    local tick = tex(r, "dgTick")
    tick:SetColorTexture(accent[1], accent[2], accent[3], 1)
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
    r.info:SetTextColor(accent[1], accent[2], accent[3])
    r.info:SetText(DG.laneBadgeText(c, lane))
    T.fitRow(r, false)
    local tipDesc = lane == "pick" and "Dungeons in your level range with quests to pick up."
        or lane == "turn" and "Completed dungeon quests ready to turn in."
        or "Active dungeon quests in your quest log."
    r.tlTip = (open and "Click to close." or "Click to open.") .. "\n" .. tipDesc
    return open
end

local function subHeadSummary(g, lane)
    if lane == "pick" then
        return DG.collapsedSummary(g)
    elseif lane == "quest" then
        return DG.questCollapsedSummary(g)
    end
    return nil
end

-- One dungeon sub-header: "Name · range" on line 1, status/count on line 2, right pill + progress bar,
-- and when collapsed a one-line summary when applicable.
function UI.paintSubHead(r, g, y, open, lane)
    lane = lane or "quest"
    local accent = LANE_ACCENT[lane] or VIOLET
    local summary = (not open) and subHeadSummary(g, lane) or nil
    place(r, y, summary and UI.SUB_H_SUMMARY or UI.SUB_H, UI.INDENT)
    if open then
        T.bd(r, PLATE[1], PLATE[2], PLATE[3], 1, accent[1], accent[2], accent[3], 0.85)
    else
        T.bd(r, PLATE[1], PLATE[2], PLATE[3], 1, 0.22, 0.27, 0.32, 1)
    end
    r.lvl:Hide()
    local hk = DG.headerKey(g.key, lane)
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
    r.title:SetText((open and T.OPEN or T.SHUT) .. " " .. DG.headerTitle(g, true, lane))
    local count = fs(r, "dgCount", 10, SECOND)
    count:ClearAllPoints()
    count:SetPoint("TOPLEFT", r, "TOPLEFT", 24, -20)
    count:SetPoint("TOPRIGHT", r, "TOPRIGHT", -(UI.PILL_W + 12), -20)
    count:SetJustifyH("LEFT")
    count:SetTextColor(SECOND[1], SECOND[2], SECOND[3])
    count:SetText(lane == "turn" and DG.turnCountText(g) or DG.countText(g))
    count:Show()
    r.info:ClearAllPoints()
    r.info:SetPoint("TOPRIGHT", r, "TOPRIGHT", -6, -6)
    r.info:SetWidth(UI.PILL_W)
    r.info:SetJustifyH("RIGHT")
    if lane == "pick" then
        local pillCol = (g.picked or 0) > 0 and BLUE or SECOND
        r.info:SetTextColor(pillCol[1], pillCol[2], pillCol[3])
        r.info:SetText(DG.pickProgressText(g))
    elseif lane == "turn" then
        r.info:SetTextColor(GREEN[1], GREEN[2], GREEN[3])
        r.info:SetText(DG.turnProgressText(g))
    else
        r.info:SetTextColor(SECOND[1], SECOND[2], SECOND[3])
        r.info:SetText(DG.progressText(g))
    end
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
    local note = fs(r, "dgNote", 10, accent)
    note:ClearAllPoints()
    if summary then
        note:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 8, 6)
        note:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -6, 6)
        note:SetJustifyH("LEFT")
        note:SetTextColor(accent[1], accent[2], accent[3])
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
            "\nClick: add to the trip and route to the giver. Right-click: details " .. T.DOT .. " Shift-click: pick · Ctrl-Shift-click: hide"
    end
end

-- One active incomplete dungeon quest row in the Questing lane.
function UI.paintQuestRow(r, row, g, y, liveRow)
    place(r, y, T.QUEST_ROW_H, UI.INDENT)
    T.bd(r, WELL[1], WELL[2], WELL[3], 1, 0.20, 0.25, 0.31, 1)
    local qRow = liveRow or { questID = row.qid, title = row.name, level = row.level, dungeon = g.key }
    r.questRow = qRow
    T.setLevel(r.lvl, qRow.level or row.level)
    r.lvl:ClearAllPoints()
    r.lvl:SetPoint("LEFT", r, "LEFT", 2, 0)
    local title = tostring(qRow.title or row.name)
    r.title:SetText(NAV.Mark(row.qid) .. title .. (qRow.isElite and " |cffff8000+|r" or ""))
    local txt = ""
    if liveRow and T.progress then
        local _, ptxt = T.progress(liveRow)
        txt = ptxt or ""
    end
    if txt == "" then
        txt = tostring(row.giver) .. " " .. T.DOT .. " " .. tostring(row.town)
    end
    r.info:SetText(txt)
    r.info:SetTextColor(0.70, 0.82, 0.90)
    T.fitRow(r, false)
    T.twoLineRow(r)
    if r.bar then
        r.bar:Hide()
    end
    local lines = {}
    for _, o in ipairs((liveRow and liveRow.objectives) or {}) do
        lines[#lines + 1] = (o.finished and "|cff1eff00" or "|cffffffff") .. tostring(o.text or "") .. "|r"
    end
    r.tlTip = title .. "  (" .. g.d.name .. ")" .. (#lines > 0 and ("\n" .. table.concat(lines, "\n")) or "") ..
        "\nClick: add to the trip and route to the next objective. Right-click: details " .. T.DOT .. " Shift-click: pick · Ctrl-Shift-click: hide"
end

-- One ready-to-turn-in dungeon quest row in the Turn In lane, matching standard Turn In rows.
function UI.paintTurnRow(r, row, g, y, entry, contentFrame, starQid)
    place(r, y, T.QUEST_ROW_H, UI.INDENT)
    T.bd(r, WELL[1], WELL[2], WELL[3], 1, 0.20, 0.25, 0.31, 1)
    local it = (entry and entry.it) or { qid = row.qid, title = row.name }
    local qRow = (entry and entry.row) or { questID = row.qid, title = row.name, level = row.level, turnin = true, dungeon = g.key }
    r.questRow = qRow
    T.setLevel(r.lvl, qRow.level or row.level)
    r.lvl:ClearAllPoints()
    local title = tostring(it.title or row.name)
    r.title:SetText(NAV.Mark(it.qid) .. title)
    local starred = (starQid ~= nil and it.qid == starQid)
    local sub = (entry and QM.TurnGroups and QM.TurnGroups.subLine(entry)) or ""
    if sub == "" then
        sub = tostring(row.giver) .. " " .. T.DOT .. " " .. tostring(row.town)
    end
    local zname = (entry and entry.zname) or g.d.name
    if entry and entry.known then
        r.info:SetText(sub)
        local ck = NAV.checkFor(r, contentFrame)
        ck.qmQid = it.qid
        pcall(ck.SetFrameLevel, ck, (r:GetFrameLevel() or 1) + 3)
        ck:ClearAllPoints()
        ck:SetPoint("LEFT", r, "LEFT", 0, 0)
        NAV.paintCheck(ck, it.qid)
        ck:Show()
        r.lvl:SetPoint("LEFT", ck, "RIGHT", 2, 0)
        T.fitRow(r, starred)
        T.twoLineRow(r)
        r.tlTip = title .. "  (" .. tostring(zname) .. ")\n+" .. NAV.comma(it.xp) .. " XP (" .. tostring(it.source) .. ")" ..
            "\nBox: counts toward the level figures below. Click the name: add the turn-in to the trip." ..
            "\nRight-click: details " .. T.DOT .. " Shift-click: pick · Ctrl-Shift-click: hide"
    else
        r.info:SetText(sub)
        r.lvl:SetPoint("LEFT", r, "LEFT", 2, 0)
        T.fitRow(r, starred)
        T.twoLineRow(r)
        r.tlTip = title .. "  (" .. tostring(zname) .. ")\nXP unknown, not counted. Click: add the turn-in to the trip." ..
            "\nRight-click: details " .. T.DOT .. " Shift-click: pick · Ctrl-Shift-click: hide"
    end
    if entry and entry.guessed then
        local m = T.MUTE
        r.info:SetText(sub .. (sub ~= "" and " " .. T.DOT .. " " or "") ..
            string.format("|cff%02x%02x%02xzone guessed|r", m[1] * 255, m[2] * 255, m[3] * 255))
    end
end

UI.rowY = { pick = {}, quest = {}, turn = {} }

-- Draws the #56B4FF DUNGEONS group at the bottom of the Pick Up lane (unpicked quests only).
function T.paintDungeonsPick(y, n, c)
    c = c or DG.collectForLane("pick", {})
    UI.rowY.pick = {}
    if not c then
        return y, n, false, 0
    end
    n = n + 1
    local h = T.row("pick", n)
    local open = UI.paintGroupHead(h, c, y, "pick")
    UI.rowY.pick[DG.laneKey("pick")] = y
    y = y - (UI.GROUP_H + 2)
    if not open then
        return y, n, true, c.questCount or 0
    end
    for _, g in ipairs(c.groups) do
        local dOpen = not g.collapsed
        n = n + 1
        local sh = T.row("pick", n)
        UI.rowY.pick[g.key] = y
        UI.paintSubHead(sh, g, y, dOpen, "pick")
        y = y - ((dOpen or not subHeadSummary(g, "pick")) and UI.SUB_H or UI.SUB_H_SUMMARY) - 2
        if dOpen then
            for _, row in ipairs(g.pickRows) do
                n = n + 1
                local r = T.row("pick", n)
                UI.paintRow(r, row, g, y - 1)
                y = y - UI.ROW_PITCH
            end
        end
    end
    return y, n, true, c.questCount or 0
end

-- Draws the #A58BFF DUNGEONS group in the Questing lane (active incomplete quests only).
function T.paintDungeons(y, n, c, byID)
    c = c or DG.collectForLane("quest", {})
    UI.rowY.quest = {}
    if not c then
        return y, n, false, 0
    end
    n = n + 1
    local h = T.row("quest", n)
    local open = UI.paintGroupHead(h, c, y, "quest")
    UI.rowY.quest[DG.laneKey("quest")] = y
    y = y - (UI.GROUP_H + 2)
    if not open then
        return y, n, true, c.questCount or 0
    end
    for _, g in ipairs(c.groups) do
        local dOpen = not g.collapsed
        n = n + 1
        local sh = T.row("quest", n)
        UI.rowY.quest[g.key] = y
        UI.paintSubHead(sh, g, y, dOpen, "quest")
        y = y - ((dOpen or not subHeadSummary(g, "quest")) and UI.SUB_H or UI.SUB_H_SUMMARY) - 2
        if dOpen then
            for _, row in ipairs(g.questRows) do
                n = n + 1
                local r = T.row("quest", n)
                UI.paintQuestRow(r, row, g, y - 1, byID and byID[row.qid] or nil)
                y = y - T.QUEST_ROW_PITCH
            end
        end
    end
    return y, n, true, c.questCount or 0
end

-- Draws the #47D18C DUNGEONS group in the Turn In lane (ready-to-turn-in quests only).
-- Returns new y, new row index, drew, and total known XP across all ready dungeon turn-ins.
function T.paintDungeonsTurn(y, n, c, entryByQid, starQid)
    c = c or DG.collectForLane("turn", {})
    UI.rowY.turn = {}
    if not c then
        return y, n, false, 0
    end
    local best = 0
    for _, g in ipairs(c.groups) do
        for _, row in ipairs(g.turnRows) do
            local entry = entryByQid and entryByQid[row.qid] or nil
            if entry and entry.known then
                best = best + (entry.it.xp or 0)
            end
        end
    end
    n = n + 1
    local h = T.row("turn", n)
    local open = UI.paintGroupHead(h, c, y, "turn")
    UI.rowY.turn[DG.laneKey("turn")] = y
    y = y - (UI.GROUP_H + 2)
    if not open then
        return y, n, true, best
    end
    local contentFrame = T.lanes and T.lanes.turn and T.lanes.turn.content
    for _, g in ipairs(c.groups) do
        local dOpen = not g.collapsed
        n = n + 1
        local sh = T.row("turn", n)
        UI.rowY.turn[g.key] = y
        UI.paintSubHead(sh, g, y, dOpen, "turn")
        y = y - UI.SUB_H - 2
        if dOpen then
            for _, row in ipairs(g.turnRows) do
                n = n + 1
                local r = T.row("turn", n)
                local entry = entryByQid and entryByQid[row.qid] or nil
                UI.paintTurnRow(r, row, g, y - 1, entry, contentFrame, starQid)
                y = y - T.QUEST_ROW_PITCH
            end
        end
    end
    return y, n, true, best
end

-- After the lanes are laid out: bring the dungeon named by Show into view.
function T.dgFinish()
    local key = UI.scrollKey
    UI.scrollKey = nil
    if not (key and T.lanes and UI.rowY) then
        return
    end
    local targetLane, top
    for _, lk in ipairs({ "pick", "quest", "turn" }) do
        if UI.rowY[lk] and UI.rowY[lk][key] then
            targetLane, top = T.lanes[lk], UI.rowY[lk][key]
            break
        end
    end
    if not (targetLane and targetLane.scroll and top) then
        return
    end
    local sf = targetLane.scroll
    local view = sf:GetHeight() or 0
    local ch = targetLane.content and targetLane.content:GetHeight() or 0
    local want = math.max(0, math.min(-top - 2, math.max(0, ch - view)))
    sf:SetVerticalScroll(want)
    T.syncThumb(targetLane)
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
