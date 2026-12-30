-- Questmeister Lanes.lua (neon chrome).
local _, QM = ...
local NAV, QUESTLOG_UNKNOWN_ZONE, ZF, asNumber, clickQuestLogButton = QM.NAV, QM.QUESTLOG_UNKNOWN_ZONE, QM.ZF, QM.asNumber, QM.clickQuestLogButton
local currentZoneCandidates, eliteQuestsShown, log, pcallVal, playerLevelNow, prepareQuestLogGroups = QM.currentZoneCandidates, QM.eliteQuestsShown, QM.log, QM.pcallVal, QM.playerLevelNow, QM.prepareQuestLogGroups
local public, questReadyForTurnIn, questZoneKey, readLiveQuestLog, setEliteQuestsShown = QM.public, QM.questReadyForTurnIn, QM.questZoneKey, QM.readLiveQuestLog, QM.setEliteQuestsShown

-- Three Lanes (0.6.0, rev 11 mockup, go-ahead Dec 3 2026 1:16 PM CST).
-- Replaces the single quest list as the main panel: Pick Up (Zone Feed pickups in a
-- zone tree), Questing (log quests with objective bars) and Turn In (ready quests,
-- level strip checks, Best set). Same data as 0.5.0: prepareQuestLogGroups, the
-- Zone Feed and NAV. No new main-chunk locals.
NAV.TL = {
    W = 860, H = 570, COLW = 270, GAP = 11, TOP = -118, FOOT = 54,
    HINT_H = 36, HINT_Y = 28,   -- help sits above the minimap button
    FOOT_HELP = 70, H_OPEN = 586,   -- help text visible, with room under the minimap button
    FOOT_ROUTE = 12, H_ROUTE = 528, -- help hidden while a route is on (same lane area, shorter frame)
    tab = "zones", open = {}, pools = {}, heads = {},
    GOLD = { 0.90, 0.76, 0.36 }, -- kept only as a fallback; chrome no longer uses gold
    STAR_COL = { 0.957, 0.773, 0.259 }, -- #F4C542, top-pick star only
    CYAN = { 0.529, 0.800, 1.0 },      -- #87CCFF
    VIOLET = { 0.722, 0.651, 1.0 },    -- #B8A6FF
    GREEN = { 0.494, 0.831, 0.627 },   -- #7ED4A0
    STEEL = { 0.55, 0.60, 0.66 },
    INK = { 16 / 255, 22 / 255, 28 / 255 },
    OFFWHITE = { 0.773, 0.816, 0.847 }, -- #C5D0D8
    MUTE = { 0.400, 0.439, 0.482 },    -- #66707B
    STEEL_HI = { 0.75, 0.81, 0.87 },   -- steel text on the dark banner
    CHECK_GREEN = "|TInterface\\Buttons\\UI-CheckBox-Check:14:14:0:0:32:32:0:32:0:32:80:230:110|t",
    UP = "|TInterface\\Buttons\\Arrow-Up-Up:12:12:0:-2|t",
    DOWN = "|TInterface\\Buttons\\Arrow-Down-Up:12:12:0:-2|t",
    FIG_H = 166, FIG_PAD = 6, FIG_GAP = 10, -- Turn In footer height, its bottom inset, gap above it
    OPEN = "|TInterface\\Buttons\\UI-MinusButton-Up:14:14|t",
    SHUT = "|TInterface\\Buttons\\UI-PlusButton-Up:14:14|t",
    DOT = "\194\183",
    REP_SHORT = { Ironforge = "IF", Darnassus = "Darn", Orgrimmar = "Org", Undercity = "UC" },
}

function NAV.TL.bd(f, r, g, b, a, er, eg, eb, ea, edge)
    pcall(function()
        f:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            tile = false, edgeSize = edge or 1,
            insets = { left = 0, right = 0, top = 0, bottom = 0 },
        })
        f:SetBackdropColor(r, g, b, a or 1)
        f:SetBackdropBorderColor(er or 0, eg or 0, eb or 0, ea or 1)
    end)
end

function NAV.TL.fs(parent, tmpl, size, r, g, b)
    local fs = parent:CreateFontString(nil, "OVERLAY", tmpl or "GameFontHighlightSmall")
    if size then
        pcall(fs.SetFont, fs, "Fonts\\FRIZQT__.TTF", size, "")
    end
    if r then
        fs:SetTextColor(r, g, b)
    end
    fs:SetJustifyH("LEFT")
    if fs.SetWordWrap then
        fs:SetWordWrap(false)
    end
    return fs
end

function NAV.TL.shown()
    return NAV.TL.frame and NAV.TL.frame:IsShown() and true or false
end

function NAV.TL.className()
    local name = public(pcallVal(UnitClass, "player"))
    return tostring(name or "Class")
end

-- The lanes are drawn from the live quest log. No saved-data stamp is kept.
function NAV.TL.paintSaved()
    local T = NAV.TL
    local f = T.frame
    if not f or not f.saved or not f.dot then
        return
    end
    if T.lastError then
        f.saved:SetText("|cffaaaaaaQuest log unavailable|r")
        f.dot:SetColorTexture(0.5, 0.5, 0.5, 1)
        return
    end
    f.saved:SetText("Live quest log")
    f.dot:SetColorTexture(0.12, 0.85, 0.25, 1)
end

-- One lane: tinted panel, header icon + label, scroll frame with a content child.
function NAV.TL.lane(f, key, n, label, icon, bg, edge, bottomPad)
    local T = NAV.TL
    local p = CreateFrame("Frame", "QuestmeisterLanes" .. key, f, BackdropTemplateMixin and "BackdropTemplate" or nil)
    p:SetWidth(T.COLW)
    p:SetPoint("TOPLEFT", f, "TOPLEFT", 14 + (n - 1) * (T.COLW + T.GAP), T.TOP)
    p:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 14 + (n - 1) * (T.COLW + T.GAP), T.FOOT)
    T.bd(p, bg[1], bg[2], bg[3], 0.92, edge[1], edge[2], edge[3], 0.9)
    local ic = p:CreateTexture(nil, "OVERLAY")
    ic:SetWidth(18)
    ic:SetHeight(18)
    ic:SetPoint("TOPLEFT", p, "TOPLEFT", 8, -6)
    ic:SetTexture(icon)
    local h = T.fs(p, "GameFontNormal", 14, edge[1], edge[2], edge[3])
    h:SetPoint("LEFT", ic, "RIGHT", 6, 0)
    h:SetText(label)
    p.head = h
    local line = p:CreateTexture(nil, "ARTWORK")
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", p, "TOPLEFT", 6, -28)
    line:SetPoint("TOPRIGHT", p, "TOPRIGHT", -6, -28)
    line:SetColorTexture(edge[1], edge[2], edge[3], 0.8)
    local sname = "QuestmeisterLanes" .. key .. "Scroll"
    local sf = CreateFrame("ScrollFrame", sname, p)
    sf:EnableMouse(true)
    sf:EnableMouseWheel(true)
    sf:SetPoint("TOPLEFT", p, "TOPLEFT", 4, -32)
    sf:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -12, bottomPad or 6)
    local c = CreateFrame("Frame", nil, sf)
    c:SetWidth(T.COLW - 16)
    c:SetHeight(10)
    sf:SetScrollChild(c)
    local track = CreateFrame("Button", nil, p)
    track:SetWidth(5)
    track:SetPoint("TOPRIGHT", p, "TOPRIGHT", -4, -32)
    track:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -4, bottomPad or 6)
    local MEDIA = QM.NEON_MEDIA or "Interface\\AddOns\\Questmeister\\media\\"
    track.bg = track:CreateTexture(nil, "BACKGROUND")
    track.bg:SetAllPoints(track)
    track.bg:SetTexture(MEDIA .. "scroll-track")
    local thumb = CreateFrame("Button", nil, track)
    thumb:SetWidth(5)
    thumb:SetHeight(24)
    thumb.tex = thumb:CreateTexture(nil, "ARTWORK")
    thumb.tex:SetAllPoints(thumb)
    thumb.tex:SetTexture(MEDIA .. "scroll-thumb")
    thumb.bloom = thumb:CreateTexture(nil, "BACKGROUND")
    thumb.bloom:SetPoint("TOPLEFT", thumb, "TOPLEFT", -4, 4)
    thumb.bloom:SetPoint("BOTTOMRIGHT", thumb, "BOTTOMRIGHT", 4, -4)
    thumb.bloom:SetTexture(MEDIA .. "scroll-thumb-hot")
    if thumb.bloom.SetBlendMode then
        thumb.bloom:SetBlendMode("ADD")
    end
    thumb.bloom:Hide()
    thumb:SetScript("OnEnter", function(self)
        local root = QM.NEON_MEDIA or "Interface\\AddOns\\Questmeister\\media\\"
        self.tex:SetTexture(root .. "scroll-thumb-hot")
        self.bloom:Show()
    end)
    thumb:SetScript("OnLeave", function(self)
        local root = QM.NEON_MEDIA or "Interface\\AddOns\\Questmeister\\media\\"
        self.tex:SetTexture(root .. "scroll-thumb")
        self.bloom:Hide()
    end)
    track:Hide()
    thumb:Hide()
    p.scroll, p.content, p.track, p.thumb, p.bottomPad = sf, c, track, thumb, bottomPad or 6
    local function wheel(_, delta)
        NAV.TL.scrollBy(p, -(delta or 0) * 36)
    end
    sf:SetScript("OnMouseWheel", wheel)
    p:EnableMouseWheel(true)
    p:SetScript("OnMouseWheel", wheel)
    track:EnableMouse(true)
    track:SetScript("OnMouseDown", function(self, button)
        if button and button ~= "LeftButton" then
            return
        end
        local _, y = GetCursorPosition()
        local scale = self.GetEffectiveScale and self:GetEffectiveScale() or 1
        local top = 0
        if self.GetTop then
            top = (self:GetTop() or 0) * scale
        end
        local h = (self:GetHeight() or 1) * scale
        local frac = 0
        if h > 0 then
            frac = math.min(1, math.max(0, (top - y) / h))
        end
        local ch = (p.content:GetHeight() or 0)
        local view = p.scroll:GetHeight() or 0
        local maxs = math.max(0, ch - view)
        p.scroll:SetVerticalScroll(frac * maxs)
        NAV.TL.syncThumb(p)
    end)
    thumb:RegisterForDrag("LeftButton")
    local function dragTick(self)
        if not self.drag then
            return
        end
        local _, y = GetCursorPosition()
        local scale = self.GetEffectiveScale and self:GetEffectiveScale() or 1
        local trackH = p.track:GetHeight() or 1
        local view = p.scroll:GetHeight() or 1
        local ch = p.content:GetHeight() or 1
        local thumbH = math.max(16, math.min(trackH, view / math.max(ch, 1) * trackH))
        local travel = math.max(1, trackH - thumbH)
        local maxs = math.max(0, ch - view)
        local nextY = self.dragScroll + ((self.dragY - y) / scale) * (maxs / travel)
        if nextY < 0 then
            nextY = 0
        elseif nextY > maxs then
            nextY = maxs
        end
        p.scroll:SetVerticalScroll(nextY)
        NAV.TL.syncThumb(p)
    end
    thumb:SetScript("OnMouseDown", function(self)
        self.drag = true
        local _, y = GetCursorPosition()
        self.dragY = y
        self.dragScroll = p.scroll:GetVerticalScroll() or 0
        if self.dragTicker then
            pcall(function() self.dragTicker:Cancel() end)
            self.dragTicker = nil
        end
        if C_Timer and C_Timer.NewTicker then
            self.dragTicker = C_Timer.NewTicker(0.05, function()
                if not self.drag then
                    if self.dragTicker then
                        pcall(function() self.dragTicker:Cancel() end)
                        self.dragTicker = nil
                    end
                    return
                end
                dragTick(self)
            end)
        end
    end)
    thumb:SetScript("OnMouseUp", function(self)
        self.drag = nil
        if self.dragTicker then
            pcall(function() self.dragTicker:Cancel() end)
            self.dragTicker = nil
        end
    end)
    thumb:SetScript("OnHide", function(self)
        self.drag = nil
        if self.dragTicker then
            pcall(function() self.dragTicker:Cancel() end)
            self.dragTicker = nil
        end
    end)
    T.pools[key] = {}
    return p
end

function NAV.TL.scrollBy(p, dy)
    if not (p and p.scroll) then
        return
    end
    local sf = p.scroll
    local view = sf:GetHeight() or 0
    local ch = p.content and p.content:GetHeight() or 0
    local maxs = math.max(0, ch - view)
    local new = (sf:GetVerticalScroll() or 0) + (dy or 0)
    if new < 0 then
        new = 0
    elseif new > maxs then
        new = maxs
    end
    sf:SetVerticalScroll(new)
    NAV.TL.syncThumb(p)
end

-- Steel track and cyan thumb; hidden when the lane's rows fit in the pane.
function NAV.TL.syncThumb(p)
    if not (p and p.scroll and p.track and p.thumb) then
        return
    end
    local sf, track, thumb = p.scroll, p.track, p.thumb
    local view = sf:GetHeight() or 0
    local ch = p.content:GetHeight() or 0
    if ch <= view + 1 or view <= 0 then
        track:Hide()
        thumb:Hide()
        sf:SetVerticalScroll(0)
        return
    end
    track:Show()
    thumb:Show()
    local maxs = ch - view
    local cur = sf:GetVerticalScroll() or 0
    if cur > maxs then
        sf:SetVerticalScroll(maxs)
        cur = maxs
    elseif cur < 0 then
        sf:SetVerticalScroll(0)
        cur = 0
    end
    local trackH = track:GetHeight() or view
    local thumbH = math.max(16, math.min(trackH, view / ch * trackH))
    thumb:SetHeight(thumbH)
    local y = 0
    if maxs > 0 and trackH > thumbH then
        y = -(cur / maxs) * (trackH - thumbH)
    end
    thumb:ClearAllPoints()
    thumb:SetPoint("TOPLEFT", track, "TOPLEFT", 0, y)
end

function NAV.TL.levelBox(parent)
    local T = NAV.TL
    local b = CreateFrame("Frame", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    b:SetWidth(24)
    b:SetHeight(16)
    T.bd(b, 0.08, 0.09, 0.11, 1, T.STEEL[1], T.STEEL[2], T.STEEL[3], 1)
    b.text = T.fs(b, "GameFontHighlightSmall", 10, 1, 1, 1)
    b.text:SetPoint("CENTER", b, "CENTER", 0, 0)
    b.text:SetJustifyH("CENTER")
    return b
end

function NAV.TL.setLevel(box, level)
    local lv = asNumber(level)
    box.text:SetText(lv and tostring(lv) or "?")
    local col = lv and type(GetQuestDifficultyColor) == "function" and pcallVal(GetQuestDifficultyColor, lv)
    if type(col) == "table" and col.r then
        box.text:SetTextColor(col.r, col.g, col.b)
    else
        box.text:SetTextColor(1, 1, 1)
    end
end

-- Pooled row button in a lane: level box, title, right-hand info, optional bar.
function NAV.TL.row(key, i)
    local T = NAV.TL
    local pool = T.pools[key]
    local r = pool[i]
    if r then
        r.laneKey = key
        return r
    end
    local lane = T.lanes[key]
    local c = lane.content
    r = CreateFrame("Button", nil, c, BackdropTemplateMixin and "BackdropTemplate" or nil)
    r:SetHeight(20)
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    local MEDIA = QM.NEON_MEDIA or "Interface\\AddOns\\Questmeister\\media\\"
    r.wash = r:CreateTexture(nil, "BACKGROUND")
    r.wash:SetAllPoints(r)
    r.wash:SetTexture(MEDIA .. "wash")
    r.wash:SetVertexColor(0.53, 0.80, 1.0, 0.16)
    r.wash:Hide()
    r.inset = r:CreateTexture(nil, "BORDER")
    r.inset:SetAllPoints(r)
    r.inset:SetTexture(MEDIA .. "inset")
    r.inset:SetVertexColor(0.53, 0.80, 1.0, 1)
    r.inset:Hide()
    r.lvl = T.levelBox(r)
    r.lvl:SetPoint("LEFT", r, "LEFT", 2, 0)
    r.info = T.fs(r, "GameFontHighlightSmall", 10, 0.62, 0.62, 0.62)
    r.info:SetJustifyH("RIGHT")
    r.info:SetPoint("RIGHT", r, "RIGHT", -2, 0)
    r.star = T.fs(r, "GameFontNormalSmall", 12, T.STAR_COL[1], T.STAR_COL[2], T.STAR_COL[3])
    r.star:SetJustifyH("CENTER")
    r.star:SetWidth(16)
    r.star:Hide()
    r.title = T.fs(r, "GameFontNormalSmall", 11, 1, 1, 1)
    if r.title.SetMaxLines then
        r.title:SetMaxLines(1)
    end
    r.title:SetPoint("LEFT", r.lvl, "RIGHT", 5, 0)
    r.title:SetPoint("RIGHT", r.info, "LEFT", -4, 0)
    r.laneKey = key
    r:SetScript("OnClick", function(self, mouseButton)
        if mouseButton == "RightButton" and self.questRow and not self.tlHeader then
            -- 0.2.7.32: right-click opens the quest detail card.
            if NAV.TL.rightDetails(mouseButton, self.questRow) then
                return
            end
        end
        if mouseButton == "LeftButton" and self.questRow and not self.tlHeader then
            -- Plain Shift + left click picks the quest for Guide me. With a chat
            -- box open it links the quest and does not pick. Ctrl + Shift opens
            -- the Suppress menu.
            if NAV.TL.shiftLink(mouseButton, self.questRow) then
                return
            end
            if QM.GuideMe and QM.GuideMe.onRowClick(mouseButton, self.questRow) then
                return
            end
            local lk = self.laneKey
            if NAV.TL.shiftHide(mouseButton, self.questRow, lk == "pick" or lk == "quest") then
                return
            end
        end
        if self.tlHeader then
            local k = self.tlHeader
            if QM.Attune and k == QM.Attune.KEY then
                QM.Attune.setClosed(NAV.TL.isOpen(k, self.tlCurrent))
            end
            NAV.TL.open[k] = not NAV.TL.isOpen(k, self.tlCurrent)
            if QM.Dungeons and QM.Dungeons.onHeaderToggle then
                QM.Dungeons.onHeaderToggle(k, NAV.TL.open[k])
            end
            NAV.TL.paint()
            return
        end
        if self.questRow then
            -- 0.2.7.4 (FR-2): shift + left click on any quest row, Pick Up included, shows the
            -- quest's full text. A plain click keeps its route behaviour.
            clickQuestLogButton(self, mouseButton)
            -- In picker mode the highlight follows the selection (PK.setSelection).
            if self.questRow and self.questRow.questID and not NAV.on("pickerMode") then
                NAV.TL.markSelected(self.questRow.questID)
            end
        end
    end)
    r:SetScript("OnEnter", function(self)
        NAV.TL.showRowChrome(self, "hover")
        if self.tlTip and GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(self.tlTip, 1, 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    r:SetScript("OnLeave", function(self)
        NAV.TL.showRowChrome(self, "idle")
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    pool[i] = r
    return r
end

-- Reset a pooled row to a plain row at y.
function NAV.TL.place(r, y, h)
    if r.dgReset then
        r.dgReset(r)
    end
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT", r:GetParent(), "TOPLEFT", 0, y)
    r:SetPoint("TOPRIGHT", r:GetParent(), "TOPRIGHT", 0, y)
    r:SetHeight(h)
    r.tlHeader, r.tlCurrent, r.questRow, r.tlTip = nil, nil, nil, nil
    pcall(r.SetBackdrop, r, nil)
    r.lvl:Show()
    -- 0.2.7.10: a reused two-line quest row still has its second line (info,
    -- and the star when shown) anchored to its title. Clear those first, or
    -- anchoring the title to the info makes a circular anchor (SetPoint error).
    r.info:ClearAllPoints()
    if r.star then
        r.star:ClearAllPoints()
    end
    r.title:ClearAllPoints()
    r.title:SetPoint("LEFT", r.lvl, "RIGHT", 5, 0)
    r.title:SetPoint("RIGHT", r.info, "LEFT", -4, 0)
    r.info:SetPoint("RIGHT", r, "RIGHT", -2, 0)
    r.info:SetTextColor(0.62, 0.62, 0.62)
    r.title:SetTextColor(1, 1, 1)
    if r.bar then
        r.bar:Hide()
    end
    if r.qmCheck then
        r.qmCheck:Hide()
        r.qmCheck.qmQid = nil
    end
    if r.star then
        r.star:Hide()
        r.star.shownStar = nil
    end
    if r.zoneFs then
        r.zoneFs:Hide()
        r.zoneFs:SetText("")
    end
    if r.qmClear then
        r.qmClear:Hide()
        r.qmClear.qmZone = nil
    end
    if r.wash then
        r.wash:Hide()
    end
    if r.inset then
        r.inset:Hide()
    end
    if r.qmTwoLine then
        NAV.TL.oneLineStyle(r)
    end
    r:Show()
end

-- 0.2.7.5 readable quest rows (Dec 13 2026). A quest row is 36 tall:
-- the quest name on the first line at 14 px, near-white #F2F6FA, with a soft
-- shadow, using the full row width; the XP, rate or progress on a dim second
-- line at 11 px, #9FB3C8. Only the second line is ever cut short, never the
-- name. The panel and the columns keep their size, so fewer rows show and the
-- lists scroll. Headers and notes keep the old one-line style.
NAV.TL.QUEST_ROW_H = 36
NAV.TL.QUEST_ROW_PITCH = 38
NAV.TL.NAME_COL = { 242 / 255, 246 / 255, 250 / 255 }
NAV.TL.SUB_COL = { 159 / 255, 179 / 255, 200 / 255 }

function NAV.TL.softShadow(fs, on)
    if not (fs and fs.SetShadowColor) then
        return
    end
    if on then
        pcall(fs.SetShadowColor, fs, 0, 0, 0, 0.9)
        pcall(fs.SetShadowOffset, fs, 1, -1)
    else
        pcall(fs.SetShadowColor, fs, 0, 0, 0, 0)
    end
end

function NAV.TL.oneLineStyle(r)
    r.qmTwoLine = nil
    pcall(r.title.SetFont, r.title, "Fonts\\FRIZQT__.TTF", 11, "")
    NAV.TL.softShadow(r.title, false)
    pcall(r.info.SetFont, r.info, "Fonts\\FRIZQT__.TTF", 10, "")
    r.info:SetJustifyH("RIGHT")
    if r.info.SetWordWrap then
        r.info:SetWordWrap(false)
    end
end

function NAV.TL.twoLineRow(r)
    local ck = r.qmCheck
    r.qmTwoLine = true
    r:SetHeight(NAV.TL.QUEST_ROW_H)
    pcall(r.title.SetFont, r.title, "Fonts\\FRIZQT__.TTF", 14, "")
    NAV.TL.softShadow(r.title, true)
    r.title:SetTextColor(NAV.TL.NAME_COL[1], NAV.TL.NAME_COL[2], NAV.TL.NAME_COL[3])
    if r.title.SetMaxLines then
        r.title:SetMaxLines(1)
    end
    r.title:ClearAllPoints()
    if ck and ck:IsShown() and r.lvl:IsShown() then
        r.title:SetPoint("TOPLEFT", r.lvl, "TOPRIGHT", 4, 1)
    elseif ck and ck:IsShown() then
        r.title:SetPoint("TOPLEFT", ck, "TOPRIGHT", 4, -3)
    elseif r.lvl:IsShown() then
        r.title:SetPoint("TOPLEFT", r.lvl, "TOPRIGHT", 4, 1)
    else
        r.title:SetPoint("TOPLEFT", r, "TOPLEFT", 6, -3)
    end
    r.title:SetPoint("RIGHT", r, "RIGHT", -4, 0)
    -- level badge and turn-in box sit on the name line
    r.lvl:ClearAllPoints()
    if ck and ck:IsShown() then
        r.lvl:SetPoint("LEFT", ck, "RIGHT", 2, 6)
    else
        r.lvl:SetPoint("TOPLEFT", r, "TOPLEFT", r.qmBanded and 8 or 2, -3)
    end
    if ck and ck:IsShown() then
        ck:ClearAllPoints()
        ck:SetPoint("TOPLEFT", r, "TOPLEFT", 0, -1)
    end
    -- second line: star (if any) then the numbers, left aligned under the name
    pcall(r.info.SetFont, r.info, "Fonts\\FRIZQT__.TTF", 11, "")
    r.info:SetTextColor(NAV.TL.SUB_COL[1], NAV.TL.SUB_COL[2], NAV.TL.SUB_COL[3])
    r.info:SetJustifyH("LEFT")
    local txt = tostring(r.info:GetText() or "")
    txt = txt:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    r.info:SetText(txt)
    local starred = r.star and r.star.shownStar
    if starred then
        r.star:ClearAllPoints()
        r.star:SetPoint("TOPLEFT", r.title, "BOTTOMLEFT", 0, -1)
    end
    r.info:ClearAllPoints()
    if starred then
        r.info:SetPoint("LEFT", r.star, "RIGHT", 1, -1)
    else
        r.info:SetPoint("TOPLEFT", r.title, "BOTTOMLEFT", 0, -2)
    end
    r.info:SetPoint("RIGHT", r, "RIGHT", -4, 0)
end

-- Size the right-hand info to its text and park the gold star in its own slot
-- so the title can use the leftover width (ellipsis comes from the font string).
function NAV.TL.fitRow(r, starred, fromTop)
    local T = NAV.TL
    local infoW = 0
    if r.info.GetStringWidth then
        infoW = r.info:GetStringWidth() or 0
    end
    if infoW < 4 then
        local raw = tostring(r.info:GetText() or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "*")
        infoW = math.max(#raw * 6, r.info:GetText() and r.info:GetText() ~= "" and 12 or 0)
    end
    infoW = math.min(124, math.ceil(infoW + 2))
    r.info:SetWidth(math.max(infoW, 1))
    r.info:ClearAllPoints()
    if fromTop then
        r.info:SetPoint("TOPRIGHT", r, "TOPRIGHT", -4, -6)
    else
        r.info:SetPoint("RIGHT", r, "RIGHT", -2, 0)
    end
    if starred and r.star then
        r.star:SetText(NAV.STAR)
        r.star:ClearAllPoints()
        if fromTop then
            r.star:SetPoint("TOPRIGHT", r.info, "TOPLEFT", -2, 1)
        else
            r.star:SetPoint("RIGHT", r.info, "LEFT", -2, 0)
        end
        r.star:Show()
        r.star.shownStar = true
        r.title:ClearAllPoints()
        T.anchorTitle(r, fromTop)
        r.title:SetPoint("RIGHT", r.star, "LEFT", -2, 0)
    else
        if r.star then
            r.star:Hide()
            r.star.shownStar = nil
        end
        r.title:ClearAllPoints()
        T.anchorTitle(r, fromTop)
        r.title:SetPoint("RIGHT", r.info, "LEFT", -4, 0)
    end
end

-- Title starts to the right of a visible check or level box, with a 4px gap,
-- so the first letters are never covered. The right edge is already set by fitRow.
function NAV.TL.anchorTitle(r, fromTop)
    local ck = r.qmCheck
    local checkOn = ck and ck:IsShown()
    local lvlOn = r.lvl:IsShown()
    if checkOn and lvlOn then
        r.titleFrom = "level"
        if fromTop then
            r.title:SetPoint("TOPLEFT", r.lvl, "TOPRIGHT", 4, -2)
        else
            r.title:SetPoint("LEFT", r.lvl, "RIGHT", 4, 0)
        end
    elseif checkOn then
        r.titleFrom = "check"
        if fromTop then
            r.title:SetPoint("TOPLEFT", ck, "TOPRIGHT", 4, 0)
        else
            r.title:SetPoint("LEFT", ck, "RIGHT", 4, 0)
        end
    elseif r.lvl:IsShown() then
        r.titleFrom = "level"
        if fromTop then
            r.title:SetPoint("TOPLEFT", r.lvl, "TOPRIGHT", 4, -2)
        else
            r.title:SetPoint("LEFT", r.lvl, "RIGHT", 4, 0)
        end
    else
        r.titleFrom = "row"
        if fromTop then
            r.title:SetPoint("TOPLEFT", r, "TOPLEFT", 6, -6)
        else
            r.title:SetPoint("LEFT", r, "LEFT", 6, 0)
        end
    end
end

function NAV.TL.hideFrom(key, n)
    local pool = NAV.TL.pools[key]
    for i = n + 1, #pool do
        pool[i]:Hide()
        pool[i].questRow = nil
        if pool[i].qmCheck then
            pool[i].qmCheck:Hide()
            pool[i].qmCheck.qmQid = nil
        end
        if pool[i].zoneFs then
            pool[i].zoneFs:Hide()
        end
    end
end

-- Current zone opens first; other zones stay collapsed until clicked.
function NAV.TL.isOpen(k, current)
    local v = NAV.TL.open[k]
    if v == nil then
        return current and true or false
    end
    return v
end

-- Header key for a zone group. A group with no log quests under its own zone
-- header (the player's zone when the log has nothing there, or a zone that
-- only has Zone Feed picks) can carry an empty key; fall back to the zone
-- name so each zone header keeps its own open or closed state.
function NAV.TL.zoneHeadKey(prefix, key, name)
    if key == nil or key == "" then
        key = string.lower(strtrim(tostring(name or "")))
    end
    return prefix .. tostring(key)
end

-- Short right-hand info for a pickup: "1050 XP · 246/min", "675 XP · chain", "575 XP · +50 Rep".
function NAV.TL.pickInfo(rec)
    local T = NAV.TL
    local xp = asNumber(rec.xp) or 0
    local head = (rec.xpSource == "level estimate" and "~" or "") .. tostring(math.floor(xp)) .. " XP"
    local reason = tostring(rec.reason or "")
    if string.match(reason, "opens a chain") then
        return head .. " " .. T.DOT .. " chain"
    end
    local amt, fac = string.match(reason, "%+(%d+) ([^,]+)")
    if amt and fac then
        local short = T.REP_SHORT[fac]
        if not short and string.match(fac, "^Storm") then
            short = "SW"
        end
        if not short then
            short = ""
            for w in string.gmatch(fac, "%a+") do
                short = short .. string.upper(string.sub(w, 1, 1))
            end
            if #short < 2 then
                short = string.sub(fac, 1, 4)
            end
        end
        return head .. " " .. T.DOT .. " +" .. amt .. " " .. short
    end
    local m = asNumber(rec.minutes)
    if m and m > 0 then
        local out = head .. " " .. T.DOT .. " " .. tostring(math.floor(xp / m + 0.5)) .. "/min"
        if rec.timeSrc == "learned" then
            out = out .. " L" .. tostring(rec.timeRuns or 1) -- learned from N runs
        elseif rec.timeSrc == "speed" then
            out = out .. " adj" -- scaled by the speed factor
        end
        return out
    end
    return head
end

-- Objective progress 0..1 and a short "3/8", summing every objective's
-- have/need (from C_QuestLog or GetQuestLogLeaderBoard, then the text).
-- Escort and event steps can honestly be 0/1; those show the objective text.
function NAV.TL.progress(row)
    local objs = type(row.objectives) == "table" and row.objectives or {}
    if #objs == 0 then
        return 1, "ready"
    end
    local have, need, maxNeed = 0, 0, 0
    local firstText, anyKill = nil, false
    for _, o in ipairs(objs) do
        local a = asNumber(o.have)
        local b = asNumber(o.need)
        if not (a and b) then
            local ta, tb = string.match(tostring(o.text or ""), "(%d+)%s*/%s*(%d+)")
            a, b = tonumber(ta), tonumber(tb)
        end
        if o.finished and (not b or b <= 0) then
            a, b = 1, 1
        elseif (not a or not b or b <= 0) and not o.finished then
            a, b = 0, 1
        end
        have = have + (a or 0)
        need = need + (b or 0)
        if (b or 0) > maxNeed then
            maxNeed = b or 0
        end
        local typ = string.lower(tostring(o.type or ""))
        if typ == "monster" or typ == "item" or typ == "object" or typ == "player" then
            anyKill = true
        end
        if not firstText and not o.finished then
            firstText = tostring(o.text or "")
        end
    end
    if need <= 0 then
        return 0, firstText and ZF.truncate(firstText, 20) or "0/1"
    end
    local frac = math.min(1, have / need)
    local typ0 = string.lower(tostring(objs[1].type or ""))
    local eventLike = (not anyKill) and maxNeed <= 1 and (typ0 == "event" or typ0 == "log" or typ0 == "eventcompleted" or typ0 == "")
    if eventLike and firstText and firstText ~= "" then
        local label = firstText:gsub("%s*:?%s*%d+%s*/%s*%d+.*", "")
        if label == "" then
            label = firstText
        end
        return frac, ZF.truncate(label, 20)
    end
    return frac, tostring(have) .. "/" .. tostring(need)
end

-- Class tab: class quests you can pick up now (the Zone Feed keeps them out of Pick Up).
-- Same eligibility and scoring as the Zone Feed, with the class-sort rule lifted.
function NAV.TL.classPicks(allRows, showElites)
    local c = ZF.zoneFeedCache
    if not ZF.zoneFeedEnsureCatalog() or not c.catalog then
        return nil, "Reading Questmeister's quest list. Class pickups fill in within a few seconds."
    end
    local Own = QM.Data and QM.Data.Own
    local level = playerLevelNow()
    local inLog, sig = {}, {}
    for _, row in ipairs(allRows) do
        if row.questID then
            inLog[row.questID] = true
            sig[#sig + 1] = tostring(row.questID)
        end
    end
    table.sort(sig)
    local completed, completedCount, haveList = ZF.zoneFeedCompletedSet()
    local pFactionKey, pRaceKey, pClassKey = ZF.zoneFeedPlayerIdentity()
    local key = table.concat({ level, completedCount, table.concat(sig, ","), tostring(showElites), tostring(pFactionKey), tostring(pRaceKey), tostring(pClassKey) }, "|")
    local SUP = QM.SUPPRESS
    if SUP and SUP.count() > 0 then
        key = key .. "|s" .. tostring(SUP.count())
    end
    local T = NAV.TL
    if T.classCache and T.classCache.key == key then
        return T.classCache.list
    end
    local uiMap, px, py = ZF.zoneFeedPlayerSpot()
    local goal, goalFaction = ZF.zoneFeedGoal()
    local pFaction, pRace, pClass = ZF.zoneFeedPlayerIdentity()
    local ctx = {
        level = level, gray = ZF.zoneFeedGrayLevel(level), inLog = inLog, completed = completed,
        haveCompletedList = haveList, zoneArea = uiMap, uiMap = uiMap,
        px = px, py = py, goal = goal, goalFaction = goalFaction,
        faction = pFaction, race = pRace, class = pClass,
    }
    local list = {}
    for _, entry in ipairs(c.catalog) do
        local f = Own and Own.Facts(entry.id) or nil
        local classes = f and f.classes or nil
        local mine = false
        if type(classes) == "table" and pClass then
            for _, cl in ipairs(classes) do
                if cl == pClass then mine = true end
            end
        end
        if mine and (entry.req or 0) <= level then
            local okE, eligible = pcall(ZF.zoneFeedEligible, entry, ctx)
            if okE and eligible then
                local okS, rec = pcall(ZF.zoneFeedScore, entry, ctx)
                if okS and type(rec) == "table" and (showElites or not rec.isElite) and not (SUP and SUP.is(rec.questID)) then
                    list[#list + 1] = rec
                end
            end
        end
    end
    table.sort(list, function(a, b)
        if a.score ~= b.score then
            return a.score > b.score
        end
        return a.questID < b.questID
    end)
    T.classCache = { key = key, list = list }
    return list
end

function NAV.TL.isClassQuest(qid)
    local Own = QM.Data and QM.Data.Own
    local f = Own and Own.Facts and qid and Own.Facts(qid) or nil
    if not (f and type(f.classes) == "table") then
        return false
    end
    local _, _, pClass = ZF.zoneFeedPlayerIdentity()
    for _, cl in ipairs(f.classes) do
        if cl == pClass then return true end
    end
    return false
end

-- Global tab: every pickup the Zone Feed already ranks, from every zone, sorted
-- by that same score. Eligibility, XP per minute, travel, elite and dungeon
-- rules, and the hunting goal all come from ZF.zoneFeedCompute. Per-zone caps
-- stay on the Zones tab. Copies are ranked here so the Zone Feed cache is left
-- as it was.
function NAV.TL.globalPicks(allRows, showElites)
    local result = ZF.zoneFeedCompute(allRows)
    if not result or result.status ~= "ok" then
        return nil, (result and result.message) or "Reading Questmeister's quest list. Global pickups fill in within a few seconds."
    end
    local SUP = QM.SUPPRESS
    local list = {}
    local function take(rows)
        for _, rec in ipairs(rows or {}) do
            if rec and (showElites or not rec.isElite) and not (SUP and SUP.is(rec.questID)) then
                local copy = {}
                for k, v in pairs(rec) do
                    copy[k] = v
                end
                list[#list + 1] = copy
            end
        end
    end
    take(result.current)
    for _, z in ipairs(result.others or {}) do
        take(z.rows)
    end
    table.sort(list, function(a, b)
        if a.score ~= b.score then
            return a.score > b.score
        end
        return a.questID < b.questID
    end)
    for n, rec in ipairs(list) do
        rec.rank = n
    end
    return list
end


function NAV.TL.rowIsSelected(r)
    if not r or not r.questRow then
        return false
    end
    local qid = r.questRow.questID
    return qid and NAV.TL.selQid == qid
end

-- The selection mark: a red right-pointing arrow in place of the level box on the
-- row of the selected quest (the planned next step the route line follows). Built-in
-- Lodestar Dart texture (media\\SelectArrow), drawn untinted; the same 16 px height as the level box, so nothing moves.
NAV.SEL_ARROW = "Interface\\AddOns\\Questmeister\\media\\SelectArrow"
NAV.TL.SEL_ARROW = NAV.SEL_ARROW

function NAV.TL.selMarkOn(r)
    local PK = NAV.PK
    local sq = PK and PK.selectedQid and PK.selectedQid()
    local q = r and not r.tlHeader and r.questRow and asNumber(r.questRow.questID)
    return sq ~= nil and q == sq
end

function NAV.TL.applySelMark(r)
    if not (r and r.lvl) then
        return
    end
    local on = NAV.TL.selMarkOn(r) and r.lvl:IsShown()
    if on and not r.selMark then
        r.selMark = r:CreateTexture(nil, "OVERLAY", nil, 7)
        r.selMark:SetTexture(NAV.SEL_ARROW)
        pcall(r.selMark.SetVertexColor, r.selMark, 1, 1, 1, 1)
    end
    if on then
        local h = r.lvl:GetHeight() or 16
        r.selMark:SetSize(h, h)
        r.selMark:ClearAllPoints()
        r.selMark:SetPoint("CENTER", r.lvl, "CENTER", 0, 0)
        r.selMark:Show()
        r.lvl:SetAlpha(0)
    elseif r.selMark then
        r.selMark:Hide()
        r.lvl:SetAlpha(1)
    end
end

function NAV.TL.showRowChrome(r, mode)
    if not (r and r.wash) then
        return
    end
    NAV.TL.applySelMark(r)
    if r.wash.SetVertexColor then
        r.wash:SetVertexColor(0.53, 0.80, 1.0, 0.16)
    end
    if r.inset and r.inset.SetVertexColor then
        r.inset:SetVertexColor(0.53, 0.80, 1.0, 1)
    end
    local picked = QM.GuideMe and QM.GuideMe.markRow and QM.GuideMe.markRow(r)
    if not picked then
        if mode == "hover" then
            r.wash:Show()
            if r.inset then
                r.inset:Hide()
            end
        else
            r.wash:Hide()
            if r.inset then
                r.inset:Hide()
            end
        end
    end
    if QM.GuideMe and QM.GuideMe.markCurrent then
        QM.GuideMe.markCurrent(r, NAV.TL.selMarkOn(r))
    end
end

function NAV.TL.markSelected(qid)
    NAV.TL.selQid = qid
    local T = NAV.TL
    for _, key in ipairs({ "Pick", "Quest", "Turn", "pick", "quest", "turn" }) do
        local pool = T.pools and T.pools[key]
        if type(pool) == "table" then
            for i = 1, #pool do
                T.showRowChrome(pool[i], "idle")
            end
        end
    end
end

function NAV.TL.setTab(tab)
    NAV.TL.tab = tab
    NAV.TL.paint()
end

function NAV.TL.paintTabs()
    local T = NAV.TL
    local f = T.frame
    f.tabGlobal.text:SetText("Global")
    for _, b in ipairs({ f.tabZones, f.tabGlobal }) do
        local active = b.tab == T.tab
        if active then
            T.bd(b, 0.07, 0.10, 0.14, 1, T.CYAN[1], T.CYAN[2], T.CYAN[3], 1)
            b.text:SetTextColor(0.84, 0.91, 0.97)
            if b.under then
                b.under:Show()
            end
        else
            T.bd(b, 0.07, 0.08, 0.10, 1, 0.22, 0.27, 0.32, 1)
            b.text:SetTextColor(T.STEEL[1], T.STEEL[2], T.STEEL[3])
            if b.under then
                b.under:Hide()
            end
        end
        if b.wash and not b.hoverOn then
            b.wash:Hide()
        end
        if b.wash and b.hoverOn and not active then
            b.wash:Show()
            T.bd(b, 0.08, 0.12, 0.16, 1, T.CYAN[1], T.CYAN[2], T.CYAN[3], 1)
            b.text:SetTextColor(0.84, 0.91, 0.97)
        end
    end
end


function NAV.TL.startSavedTicker()
    NAV.TL.stopSavedTicker()
    if C_Timer and C_Timer.NewTicker then
        NAV.TL.savedTicker = C_Timer.NewTicker(15, function()
            NAV.TL.paintSaved()
        end)
    end
end

function NAV.TL.stopSavedTicker()
    if NAV.TL.savedTicker then
        pcall(function()
            NAV.TL.savedTicker:Cancel()
        end)
        NAV.TL.savedTicker = nil
    end
end

function NAV.TL.applyGlass()
    local f = NAV.TL.frame
    if f and QM.SetNeonFill then
        QM.SetNeonFill(f, NAV.on("lanesGlass") and "light" or "solid")
    end
end

function NAV.TL.ensure()
    local T = NAV.TL
    if T.frame then
        return T.frame
    end
    local f = CreateFrame("Frame", "QuestmeisterLanesFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    if QM.scaleFrame then
        QM.scaleFrame(f)
    end
    f:SetWidth(T.W)
    f:SetHeight(T.H)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 30)
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:Hide()
    -- Drag from the header band only (title, tabs, elite toggle, summary).
    -- Lane rows and header buttons keep their clicks. The new spot lasts
    -- for this session; a /reload puts the frame back at its default.
    local dragBand = CreateFrame("Frame", nil, f)
    dragBand:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    dragBand:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
    dragBand:SetHeight(-T.TOP)
    f.dragBand = dragBand
    if QM.allowSessionDrag then
        QM.allowSessionDrag(dragBand, f)
    end
    if QM.ApplyNeonChrome then
        QM.ApplyNeonChrome(f, { fill = (NAV.on("lanesGlass") and "light" or "solid"), state = "idle" })
        if QM.ApplyNeonHeaderBand then
            -- Title, tabs, Show Elite and the summary, down to the top of the lane headers.
            QM.ApplyNeonHeaderBand(f, -T.TOP)
        end
    else
        T.bd(f, 0.035, 0.035, 0.04, 0.96, T.CYAN[1], T.CYAN[2], T.CYAN[3], 1, 2)
    end
    if type(UISpecialFrames) == "table" then
        tinsert(UISpecialFrames, "QuestmeisterLanesFrame")
    end

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    title:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -12)
    pcall(title.SetFont, title, "Fonts\\MORPHEUS.TTF", 26, "")
    title:SetTextColor(0.84, 0.90, 0.96)
    title:SetText("Questmeister")
    f.title = title

    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -4, -4)
    close:SetScript("OnClick", function()
        f:Hide()
    end)
    -- 0.2.6.1: Rescan brings back every quest suppressed on this character. It is the
    -- only way back. Small, beside the title, never at the top of the screen.
    local rescan = CreateFrame("Button", "QuestmeisterRescanButton", f, "UIPanelButtonTemplate")
    rescan:SetWidth(84)
    rescan:SetHeight(20)
    rescan:SetPoint("LEFT", title, "RIGHT", 14, -2)
    rescan:SetText("Rescan")
    rescan:RegisterForClicks("LeftButtonUp")
    rescan:SetScript("OnClick", function()
        if QM.RescanSuppressed then
            QM.RescanSuppressed()
        end
    end)
    rescan:SetScript("OnEnter", function(self)
        if GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:SetText("Rescan: put every suppressed quest back in Pick Up and Questing.", 1, 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    rescan:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    f.rescan = rescan
    if QM.GuideMe and QM.GuideMe.ensureButtons then
        QM.GuideMe.ensureButtons(f, rescan)
    end
    local saved = T.fs(f, "GameFontHighlightSmall", 11, 0.8, 0.8, 0.8)
    saved:SetJustifyH("RIGHT")
    saved:SetPoint("RIGHT", close, "LEFT", -6, 0)
    local dot = f:CreateTexture(nil, "OVERLAY")
    dot:SetWidth(8)
    dot:SetHeight(8)
    dot:SetPoint("RIGHT", saved, "LEFT", -6, 0)
    dot:SetColorTexture(0.12, 0.85, 0.25, 1)
    f.saved, f.dot = saved, dot

    local function tabButton(tab, label, w)
        local b = CreateFrame("Button", nil, f, BackdropTemplateMixin and "BackdropTemplate" or nil)
        b:SetWidth(w)
        b:SetHeight(22)
        b.tab = tab
        b.text = T.fs(b, "GameFontNormal", 12)
        b.text:SetPoint("CENTER", b, "CENTER", 0, 0)
        b.text:SetJustifyH("CENTER")
        b.text:SetText(label)
        local MEDIA = QM.NEON_MEDIA or "Interface\\AddOns\\Questmeister\\media\\"
        b.wash = b:CreateTexture(nil, "BACKGROUND")
        b.wash:SetAllPoints(b)
        b.wash:SetTexture(MEDIA .. "wash")
        b.wash:SetVertexColor(0.53, 0.80, 1.0, 0.18)
        b.wash:Hide()
        b.under = b:CreateTexture(nil, "OVERLAY")
        b.under:SetHeight(2)
        b.under:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 2, 1)
        b.under:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -2, 1)
        b.under:SetTexture(MEDIA .. "underline")
        b.under:SetVertexColor(0.53, 0.80, 1.0, 1)
        b.under:Hide()
        b:SetScript("OnClick", function(self)
            NAV.TL.setTab(self.tab)
        end)
        b:SetScript("OnEnter", function(self)
            self.hoverOn = true
            NAV.TL.paintTabs()
        end)
        b:SetScript("OnLeave", function(self)
            self.hoverOn = nil
            NAV.TL.paintTabs()
        end)
        return b
    end
    f.tabZones = tabButton("zones", "Zones", 80)
    f.tabZones:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -50)
    f.tabGlobal = tabButton("global", "Global", 120)
    f.tabGlobal:SetPoint("LEFT", f.tabZones, "RIGHT", 6, 0)

    -- key: level box = quest level, star = top pick (XP per minute)
    local key = CreateFrame("Frame", nil, f, BackdropTemplateMixin and "BackdropTemplate" or nil)
    f.keyBox = key
    key:SetWidth(320)
    key:SetHeight(24)
    key:SetPoint("TOP", f, "TOP", -10, -49)
    T.bd(key, 0.07, 0.08, 0.10, 1, 0.22, 0.27, 0.32, 1)
    local kb = T.levelBox(key)
    kb:SetPoint("LEFT", key, "LEFT", 6, 0)
    T.setLevel(kb, 15)
    kb.text:SetTextColor(1, 1, 1)
    local kt = T.fs(key, "GameFontHighlightSmall", 10, 0.8, 0.8, 0.8)
    kt:SetPoint("LEFT", kb, "RIGHT", 5, 0)
    kt:SetText("= quest level   " .. NAV.STAR .. " = top pick (XP per minute)")
    f.keyText = kt

    local pill = CreateFrame("Button", nil, f, BackdropTemplateMixin and "BackdropTemplate" or nil)
    pill:SetWidth(248)
    pill:SetHeight(22)
    pill:SetPoint("TOPRIGHT", f, "TOPRIGHT", -18, -50)
    local sw = CreateFrame("Frame", nil, pill, BackdropTemplateMixin and "BackdropTemplate" or nil)
    sw:SetWidth(28)
    sw:SetHeight(14)
    sw:SetPoint("LEFT", pill, "LEFT", 6, 0)
    local knob = CreateFrame("Frame", nil, sw, BackdropTemplateMixin and "BackdropTemplate" or nil)
    knob:SetWidth(12)
    knob:SetHeight(12)
    pill.sw, pill.knob = sw, knob
    pill.text = T.fs(pill, "GameFontHighlightSmall", 11)
    pill.text:SetPoint("LEFT", sw, "RIGHT", 6, 0)
    pill.text:SetPoint("RIGHT", pill, "RIGHT", -6, 0)
    pill:SetScript("OnClick", function()
        setEliteQuestsShown(not eliteQuestsShown())
        NAV.TL.paint()
    end)
    f.pill = pill

    local summary = T.fs(f, "GameFontHighlight", 12, 0.85, 0.85, 0.85)
    summary:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -88)
    summary:SetPoint("TOPRIGHT", f, "TOPRIGHT", -18, -88)
    f.summary = summary

    -- Keep the drag band under header buttons so their clicks still work.
    if f.dragBand and f.dragBand.SetFrameLevel and f.GetFrameLevel then
        local base = f:GetFrameLevel()
        pcall(f.dragBand.SetFrameLevel, f.dragBand, base + 1)
        for _, w in ipairs({ close, f.rescan, f.guideMe, f.guideClear, f.tabZones, f.tabGlobal, f.keyBox, f.pill }) do
            if w and w.SetFrameLevel then
                pcall(w.SetFrameLevel, w, base + 3)
            end
        end
    end

    T.lanes = {}
    T.lanes.pick = T.lane(f, "Pick", 1, "PICK UP", "Interface\\GossipFrame\\AvailableQuestIcon",
        { 0.05, 0.09, 0.16 }, { T.CYAN[1], T.CYAN[2], T.CYAN[3] })
    T.lanes.quest = T.lane(f, "Quest", 2, "QUESTING", "Interface\\GossipFrame\\IncompleteQuestIcon",
        { 0.10, 0.07, 0.16 }, { T.VIOLET[1], T.VIOLET[2], T.VIOLET[3] })
    T.lanes.turn = T.lane(f, "Turn", 3, "TURN IN", "Interface\\RaidFrame\\ReadyCheck-Ready",
        { 0.04, 0.12, 0.08 }, { T.GREEN[1], T.GREEN[2], T.GREEN[3] }, T.FIG_H + T.FIG_PAD + T.FIG_GAP)
    T.pools.pick, T.pools.quest, T.pools.turn = T.pools.Pick, T.pools.Quest, T.pools.Turn
    T.buildFigures(T.lanes.turn)

    local hint = T.fs(f, "GameFontDisableSmall", 10, 0.6, 0.6, 0.6)
    if hint.SetWordWrap then
        hint:SetWordWrap(true)
    end
    hint:SetJustifyV("TOP")
    hint:SetHeight(T.HINT_H)
    hint:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 18, T.HINT_Y)
    hint:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -18, T.HINT_Y)
    hint:SetText("Pick Up, Questing and Turn In: click a zone header to open or close it. Pick Up opens your current zone first. Questing and Turn In open the zone of the top (starred) quest first; other zones stay collapsed with a count. Click any quest to route there. Right-click a quest to read its details. Shift-click a quest to pick it for Guide me. Ctrl-Shift-click a Questing or Pick Up quest to hide it.")
    f.hint = hint

    f:SetScript("OnShow", function()
        NAV.TL.applyFoot()
        NAV.TL.paint()
        NAV.TL.startSavedTicker()
    end)
    f:SetScript("OnHide", function()
        NAV.TL.stopSavedTicker()
    end)
    T.frame = f
    return f
end

-- Label the Rescan button with how many quests are suppressed.
function NAV.TL.paintRescan()
    local f = NAV.TL.frame
    if not (f and f.rescan) then
        return
    end
    local n = QM.SUPPRESS and QM.SUPPRESS.count() or 0
    f.rescan:SetText(n > 0 and ("Rescan (" .. n .. ")") or "Rescan")
    f.rescan:SetAlpha(n > 0 and 1 or 0.55)
end

-- Fixed figures under the Turn In list: XP, bar, banner, Best set, buttons.
-- Top to bottom: Current XP (left) and Next level (right), the XP bar (purple = current XP,
-- green = XP the listed turn-ins add), Still needed / Turn-ins listed, the banner, Best set,
-- the note, and the buttons. The footer has an opaque fill so rows scrolling underneath never show.
function NAV.TL.buildFigures(p)
    local T = NAV.TL
    local g = CreateFrame("Frame", nil, p, BackdropTemplateMixin and "BackdropTemplate" or nil)
    g:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 8, T.FIG_PAD)
    g:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -8, T.FIG_PAD)
    g:SetHeight(T.FIG_H)
    pcall(function()
        g:SetFrameLevel(p:GetFrameLevel() + 10)
    end)
    T.bd(g, 0.03, 0.09, 0.06, 1, 0, 0, 0, 0)
    local sep = g:CreateTexture(nil, "ARTWORK")
    sep:SetHeight(1)
    sep:SetPoint("TOPLEFT", g, "TOPLEFT", 0, 0)
    sep:SetPoint("TOPRIGHT", g, "TOPRIGHT", 0, 0)
    sep:SetColorTexture(0.20, 0.62, 0.28, 0.9)
    g.sep = sep
    g.curL = T.fs(g, "GameFontHighlightSmall", 11, 0.85, 0.85, 0.85)
    g.curL:SetPoint("TOPLEFT", g, "TOPLEFT", 0, -8)
    g.nextL = T.fs(g, "GameFontHighlightSmall", 11, 0.85, 0.85, 0.85)
    g.nextL:SetJustifyH("RIGHT")
    g.nextL:SetPoint("TOPRIGHT", g, "TOPRIGHT", 0, -8)
    -- Bar: a 1 px bordered track holding two StatusBars. The green one (turn-in preview) sits
    -- under the purple one (current XP), so green shows from where purple ends. Both are
    -- value-driven, so there is no pixel width to compute.
    local box = CreateFrame("Frame", nil, g, BackdropTemplateMixin and "BackdropTemplate" or nil)
    box:SetPoint("TOPLEFT", g, "TOPLEFT", 0, -25)
    box:SetPoint("TOPRIGHT", g, "TOPRIGHT", 0, -25)
    box:SetHeight(14)
    T.bd(box, 0.07, 0.05, 0.11, 1, 0.30, 0.38, 0.34, 1)
    g.barBox = box
    local function mkBar(r, gr, b, a)
        local sb = CreateFrame("StatusBar", nil, box)
        sb:SetPoint("TOPLEFT", box, "TOPLEFT", 1, -1)
        sb:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -1, 1)
        sb:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
        sb:SetStatusBarColor(r, gr, b, a)
        sb:SetMinMaxValues(0, 1)
        sb:SetValue(0)
        return sb
    end
    g.turnBar = mkBar(0.18, 0.78, 0.36, 0.85)
    g.bar = mkBar(0.58, 0.30, 0.85, 1)
    pcall(function()
        g.bar:SetFrameLevel(g.turnBar:GetFrameLevel() + 1)
    end)
    g.needL = T.fs(g, "GameFontHighlightSmall", 11, 0.85, 0.85, 0.85)
    g.needL:SetPoint("TOPLEFT", g, "TOPLEFT", 0, -44)
    g.listL = T.fs(g, "GameFontHighlightSmall", 11, 0.85, 0.85, 0.85)
    g.listL:SetJustifyH("RIGHT")
    g.listL:SetPoint("TOPRIGHT", g, "TOPRIGHT", 0, -44)
    local ban = CreateFrame("Frame", nil, g, BackdropTemplateMixin and "BackdropTemplate" or nil)
    ban:SetPoint("TOPLEFT", g, "TOPLEFT", 0, -62)
    ban:SetPoint("TOPRIGHT", g, "TOPRIGHT", 0, -62)
    ban:SetHeight(24)
    ban.text = T.fs(ban, "GameFontNormal", 12, 0.12, 0.09, 0)
    ban.text:SetPoint("CENTER", ban, "CENTER", 0, 0)
    ban.text:SetJustifyH("CENTER")
    g.ban = ban
    g.bestL = T.fs(g, "GameFontNormal", 12, 0.12, 1, 0.12)
    g.bestL:SetPoint("TOPLEFT", g, "TOPLEFT", 0, -92)
    g.bestL:SetPoint("TOPRIGHT", g, "TOPRIGHT", 0, -92)
    g.note = T.fs(g, "GameFontDisableSmall", 10, 0.65, 0.65, 0.65)
    if g.note.SetWordWrap then
        g.note:SetWordWrap(true)
    end
    g.note:SetPoint("TOPLEFT", g, "TOPLEFT", 0, -108)
    g.note:SetPoint("TOPRIGHT", g, "TOPRIGHT", 0, -108)
    g.note:SetHeight(28)
    g.note:SetJustifyV("TOP")
    local function mk(label, w, fn)
        local b = CreateFrame("Button", nil, g, "UIPanelButtonTemplate")
        b:SetWidth(w)
        b:SetHeight(20)
        b:SetText(label)
        b:SetScript("OnClick", fn)
        return b
    end
    g.best = mk("Best set", 66, function()
        NAV.strip.manual = false
        NAV.strip.checks, NAV.strip.how = {}, {}
        if not NAV.on("navAutoPick") then
            local st = NAV.StripCompute(nil, NAV.playerPos())
            for _, it in ipairs(st.items or {}) do
                NAV.strip.checks[it.qid] = st.inBest[it.qid] or false
                NAV.strip.how[it.qid] = "auto"
            end
            NAV.strip.manual = true
            NAV.StripResum()
        end
        Questmeister.RefreshQuestLog()
        NAV.UpdateReadout()
    end)
    g.best:SetPoint("BOTTOMLEFT", g, "BOTTOMLEFT", 0, 4)
    g.route = mk("Route best set", 100, function()
        NAV.RouteBestSet()
    end)
    g.route:SetPoint("LEFT", g.best, "RIGHT", 5, 0)
    g.clear = mk("Clear trip", 72, function()
        NAV.Clear()
    end)
    g.clear:SetPoint("LEFT", g.route, "RIGHT", 5, 0)
    p.figs = g
    p.content.tlFigures = function()
        NAV.TL.paintFigures()
    end
end

function NAV.TL.paintFigures()
    local T = NAV.TL
    local g = T.lanes and T.lanes.turn and T.lanes.turn.figs
    if not g then
        return
    end
    local st = NAV.stripState or {}
    NAV.StripResum()
    if st.status == "max" or st.status or not st.xp then
        local why = (st.status == "max") and "Max level: no XP to go." or "XP not readable right now."
        g.curL:SetText(why)
        g.nextL:SetText("")
        g.bar:SetValue(0)
        g.turnBar:SetValue(0)
        g.turnBar:Hide()
        g.needL:SetText("")
        g.listL:SetText("")
        g.ban:Hide()
        g.bestL:SetText("")
        g.note:SetText("")
        return
    end
    local total = 0
    for _, it in ipairs(st.items or {}) do
        total = total + it.xp
    end
    local target = st.target or st.need or 0
    g.curL:SetText("Current XP |cffffffff" .. NAV.comma(st.xp) .. "|r")
    g.nextL:SetText("Next level |cffffffff" .. NAV.comma(st.xpMax) .. "|r")
    local barMax = math.max(1, st.xpMax)
    g.bar:SetMinMaxValues(0, barMax)
    g.bar:SetValue(math.min(st.xp, barMax))
    -- Green preview: the checked turn-ins' XP, or every listed turn-in when none are checked.
    local turnXP = (st.checkedXP or 0) > 0 and st.checkedXP or total
    g.turnBar:SetMinMaxValues(0, barMax)
    if turnXP > 0 and st.xp < st.xpMax then
        g.turnBar:SetValue(math.min(barMax, st.xp + turnXP))
        g.turnBar:Show()
    else
        g.turnBar:SetValue(0)
        g.turnBar:Hide()
    end
    g.needL:SetText("Still needed |cffffffff" .. NAV.comma(target) .. "|r" .. (st.nextCap and " (2 lv)" or ""))
    g.listL:SetText("Turn-ins listed |cff1eff00+" .. NAV.comma(total) .. "|r")
    local sum = st.checkedXP or 0
    g.ban:Show()
    if sum >= target and target > 0 then
        T.bd(g.ban, 0.08, 0.14, 0.18, 1, T.CYAN[1], T.CYAN[2], T.CYAN[3], 1)
        g.ban.text:SetTextColor(0.84, 0.91, 0.97)
        g.ban.text:SetText(T.UP .. " READY TO LEVEL " .. T.DOT .. " " .. NAV.comma(sum - target) .. " XP TO SPARE")
    else
        T.bd(g.ban, 0.10, 0.11, 0.13, 1, 0.45, 0.50, 0.56, 1)
        g.ban.text:SetTextColor(T.STEEL_HI[1], T.STEEL_HI[2], T.STEEL_HI[3])
        g.ban.text:SetText(T.DOWN .. " " .. NAV.comma(target - sum) .. " XP short of the next level")
    end
    local nb = #(st.best or {})
    local bestText
    if #(st.items or {}) == 0 then
        bestText = "|cffaaaaaaNothing ready with known XP.|r"
    elseif total < target then
        bestText = string.format("%s Best set: all %d +%s (short %s)", T.CHECK_GREEN, #st.items, NAV.comma(total), NAV.comma(target - total))
    else
        bestText = string.format("%s Best set (%d quest%s) +%s", T.CHECK_GREEN, nb, nb == 1 and "" or "s", NAV.comma(st.bestXP or 0))
    end
    g.bestL:SetText(bestText)
    local note = {}
    if #(st.items or {}) > 0 and total >= target then
        if nb == #st.items then
            note[#note + 1] = "Fewest quests to level: all " .. nb .. " needed here"
        else
            note[#note + 1] = "Fewest quests to level: " .. nb .. " of " .. #st.items
        end
    end
    if st.note then
        note[#note + 1] = st.note
    end
    for _, it in ipairs(st.unknown or {}) do
        note[#note + 1] = ZF.truncate(tostring(it.title), 28) .. " XP not counted"
    end
    local stops = NAV.trip and NAV.trip.stops or {}
    if #stops > 0 then
        note[#note + 1] = string.format("Trip: %d stop%s%s", #stops, #stops == 1 and "" or "s",
            NAV.trip.levelAt and (", level up at stop " .. NAV.trip.levelAt) or "")
    end
    g.note:SetText(table.concat(note, " " .. T.DOT .. " "))
end

-- Nearest in-progress quest (not a ready turn-in). Fallback: the first Questing row,
-- so the star still appears when travel time is unknown.
function NAV.TL.nearestQuestTitle(groups, here)
    local best
    if here then
        local bestM, bestAtt
        local ctx = { budget = 0 }
        for _, g in ipairs(groups or {}) do
            for _, row in ipairs(g.rows or {}) do
                if row.questID and not questReadyForTurnIn(row) then
                    local stop = NAV.objectiveStop(row, here)
                    if stop then
                        local m = NAV.minutes(here, stop, ctx)
                        local att = QM.Attune and QM.Attune.isStep(row.questID) or false
                        if not bestM or m < bestM or (m == bestM and att and not bestAtt) then
                            best, bestM, bestAtt = row.title, m, att
                        end
                    end
                end
            end
        end
    end
    if not best then
        for _, g in ipairs(groups or {}) do
            for _, row in ipairs(g.rows or {}) do
                if row.questID and not questReadyForTurnIn(row) then
                    return row.title
                end
            end
        end
    end
    return best
end

-- ---------------------------------------------------------------- Pick Up area bands
-- 0.2.1, Option A: Pick Up quests whose givers stand relatively
-- close together are listed together under a dim "Same area" sub-header with one thin
-- colored bar down the far left of the group's rows. No fixed yard threshold: within one
-- zone map, givers join when the gap between them is at most AREA_GAP times the median
-- nearest-neighbour spacing of that zone's givers. As a relative guard a band is never
-- linked across more than AREA_SPAN_CAP of the zone map's diagonal. Groups need at least
-- two quests; the rest go last under "Scattered" with no bar.
NAV.TL.AREA_GAP = 2
NAV.TL.AREA_SPAN_CAP = 0.15
-- Kept clear of the route colors (Picker.lua PK.COLORS), the elite orange and the gold star.
NAV.TL.AREA_COLORS = {
    { 0.180, 0.769, 0.714 }, -- teal #2EC4B6
    { 0.839, 0.365, 0.694 }, -- magenta #D65DB1
    { 0.561, 0.749, 0.498 }, -- sage #8FBF7F
    { 0.604, 0.647, 0.694 }, -- slate gray #9AA5B1
    { 0.659, 0.624, 0.569 }, -- taupe #A89F91
}
NAV.TL.areaBars = {}
NAV.TL.BAND_PITCH = 37 -- 0.2.7.5: a Pick Up row's slot: 20 px row plus 1 px (pickRow)
NAV.TL.BAND_GAP = 2

-- Giver spot of a Pick Up record as { map, x, y } (0-1 fractions), or nil.
function NAV.TL.giverPoint(rec)
    local g = rec and rec.giver
    if type(g) ~= "table" then
        return nil
    end
    local map = asNumber(g.map) or asNumber(g.uiMapId)
    local x, y = asNumber(g.x), asNumber(g.y)
    if not (map and x and y) then
        return nil
    end
    -- Zone Feed giver spots are in map percent.
    return { map = map, x = x / 100, y = y / 100 }
end

-- Split the picks of one zone into area bands. Returns a list of sections in display
-- order ({ recs, color, label } for each band, then { recs, scattered = true }), or nil
-- when no band has two or more quests (the plain list is shown then).
function NAV.TL.areaBands(picks)
    local T = NAV.TL
    local byMap, loose = {}, {}
    for pos, rec in ipairs(picks) do
        local p = T.giverPoint(rec)
        if p then
            p.rec, p.pos = rec, pos
            byMap[p.map] = byMap[p.map] or {}
            table.insert(byMap[p.map], p)
        else
            loose[#loose + 1] = { rec = rec, pos = pos }
        end
    end
    local here = NAV.playerPos()
    local bands = {}
    for map, pts in pairs(byMap) do
        if #pts < 2 then
            loose[#loose + 1] = pts[1]
        else
            -- Yards when every giver has a world position, else map fractions.
            local useYards = true
            for _, p in ipairs(pts) do
                if not NAV.fillWorld(p) then
                    useYards = false
                    break
                end
            end
            local function dist(a, b)
                if useYards then
                    return NAV.yards(a, b)
                end
                return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
            end
            local diag = math.sqrt(2)
            if useYards then
                local c1 = { map = map, x = 0, y = 0 }
                local c2 = { map = map, x = 1, y = 1 }
                diag = NAV.yards(c1, c2) or diag
            end
            local nn = {}
            for a = 1, #pts do
                local best
                for b = 1, #pts do
                    if a ~= b then
                        local d = dist(pts[a], pts[b])
                        if d and (not best or d < best) then
                            best = d
                        end
                    end
                end
                nn[#nn + 1] = best or math.huge
            end
            table.sort(nn)
            local mid = #nn % 2 == 1 and nn[(#nn + 1) / 2] or (nn[#nn / 2] + nn[#nn / 2 + 1]) / 2
            local link = math.min(T.AREA_GAP * mid, T.AREA_SPAN_CAP * diag)
            -- Single linkage: givers within `link` of any member share a band.
            local up = {}
            for a = 1, #pts do
                up[a] = a
            end
            local function root(a)
                while up[a] ~= a do
                    up[a] = up[up[a]]
                    a = up[a]
                end
                return a
            end
            for a = 1, #pts do
                for b = a + 1, #pts do
                    local d = dist(pts[a], pts[b])
                    if d and d <= link then
                        up[root(a)] = root(b)
                    end
                end
            end
            local sets = {}
            for a = 1, #pts do
                local r = root(a)
                sets[r] = sets[r] or {}
                table.insert(sets[r], pts[a])
            end
            for _, set in pairs(sets) do
                if #set >= 2 then
                    table.sort(set, function(u, v)
                        return u.pos < v.pos
                    end)
                    local near = false
                    if here and here.map == map then
                        for _, p in ipairs(set) do
                            local d = dist(here, p)
                            if d and d <= math.max(link, 0) then
                                near = true
                                break
                            end
                        end
                    end
                    bands[#bands + 1] = { pts = set, first = set[1].pos, near = near }
                else
                    loose[#loose + 1] = set[1]
                end
            end
        end
    end
    if #bands == 0 then
        return nil
    end
    table.sort(bands, function(u, v)
        return u.first < v.first
    end)
    table.sort(loose, function(u, v)
        return u.pos < v.pos
    end)
    local out = {}
    for b, band in ipairs(bands) do
        local recs = {}
        for _, p in ipairs(band.pts) do
            recs[#recs + 1] = p.rec
        end
        -- The client names only the player's own sub-zone, so a band is named when the
        -- player stands in it; other bands read "Same area (n)".
        local sub = band.near and type(GetSubZoneText) == "function" and public(pcallVal(GetSubZoneText)) or nil
        if type(sub) ~= "string" or sub == "" then
            sub = nil
        end
        out[#out + 1] = {
            recs = recs,
            color = T.AREA_COLORS[(b - 1) % #T.AREA_COLORS + 1],
            label = sub and string.format("Same area: %s (%d)", sub, #recs) or string.format("Same area (%d)", #recs),
        }
    end
    if #loose > 0 then
        local recs = {}
        for _, p in ipairs(loose) do
            recs[#recs + 1] = p.rec
        end
        out[#out + 1] = { recs = recs, scattered = true, label = string.format("Scattered (%d)", #recs) }
    end
    return out
end

function NAV.TL.paintPick(groups, label, allRows, showElites)
    local T = NAV.TL
    local c = T.lanes.pick.content
    local y, n, total = 0, 0, 0
    for _, bar in ipairs(T.areaBars) do
        bar:Hide()
    end
    local barsUsed = 0
    -- Dec 5 2026: the band bar is segmented, one segment per row: the row's slot
    -- (T.BAND_PITCH) less T.BAND_GAP, so segments sit T.BAND_GAP pixels apart.
    local function areaBar(top, col)
        barsUsed = barsUsed + 1
        local bar = T.areaBars[barsUsed]
        if not bar then
            bar = c:CreateTexture(nil, "ARTWORK")
            T.areaBars[barsUsed] = bar
        end
        bar:SetColorTexture(col[1], col[2], col[3], 0.9)
        bar:ClearAllPoints()
        bar:SetPoint("TOPLEFT", c, "TOPLEFT", 1, top)
        bar:SetSize(3, T.BAND_PITCH - T.BAND_GAP)
        bar:Show()
    end
    local function subHeader(text, tip)
        n = n + 1
        local r = T.row("pick", n)
        T.place(r, y, 14)
        r.lvl:Hide()
        r.title:ClearAllPoints()
        r.title:SetPoint("LEFT", r, "LEFT", 8, 0)
        r.title:SetPoint("RIGHT", r, "RIGHT", -4, 0)
        r.title:SetText("|cff8c8c8c" .. text .. "|r")
        r.info:SetText("")
        r.tlTip = tip
        y = y - 15
    end
    local function header(k, text, current, count, defaultOpen)
        n = n + 1
        local r = T.row("pick", n)
        T.place(r, y, 22)
        local open = T.paintOpenHead(r, k, text, current, count, defaultOpen)
        y = y - 25
        return open
    end
    local function pickRow(rec, starred, banded)
        n = n + 1
        local r = T.row("pick", n)
        T.place(r, y - 1, T.QUEST_ROW_H)
        r.questRow = rec
        -- 0.2.1: banded rows leave room for the area bar left of the level badge.
        r.qmBanded = banded and true or nil
        r.lvl:ClearAllPoints()
        r.lvl:SetPoint("LEFT", r, "LEFT", banded and 8 or 2, 0)
        T.setLevel(r.lvl, rec.level)
        r.title:SetText(NAV.Mark(rec.questID) .. tostring(rec.title) .. (rec.isElite and " |cffff8000+|r" or ""))
        r.info:SetText(T.pickInfo(rec))
        T.fitRow(r, starred)
        T.twoLineRow(r)
        local fh, fr = ZF.zoneFeedRowParts(rec, rec.rank, nil)
        r.tlTip = fh .. "\n" .. fr .. "\nClick: add to the trip and route to the giver. Right-click: details · Shift-click: pick · Ctrl-Shift-click: hide"
        if rec.available and rec.questID == 635 and not rec.giver then
            r.tlTip = fh .. "\n" .. fr .. "\nUse the Pendant of Myzrael from your bags to start this quest. Right-click: details · Shift-click: pick · Ctrl-Shift-click: hide"
        end
        if QM.QuestNotes and QM.QuestNotes.Has(rec.questID) then
            local qn = QM.QuestNotes.Get(rec.questID, "pick", T.giverPoint(rec))
            if qn then
                local original = tostring(r.info:GetText() or "")
                -- Keep the usual XP and rate; add a short note only when both fit.
                local fitted = false
                for _, short in ipairs({ qn.row or qn.text, (qn.compact and qn.compact[#qn.compact]) or qn.text }) do
                    r.info:SetText(original .. " " .. T.DOT .. " " .. short)
                    local okw, w = pcall(r.info.GetStringWidth, r.info)
                    -- Leave room for the level badge and the Guide me check box.
                    if okw and type(w) == "number" and w <= T.COLW - 90 then
                        fitted = true
                        break
                    end
                end
                if not fitted then
                    r.info:SetText(original)
                end
                r.tlTip = fh .. "\n" .. fr .. "\n\n" .. qn.text .. (qn.detail and ("\n" .. qn.detail) or "") ..
                    "\n\nClick: add to the trip and route to the giver. Right-click: details · Shift-click: pick · Ctrl-Shift-click: hide"
            end
        end
        y = y - T.QUEST_ROW_PITCH
    end
    if T.tab == "global" then
        local list, msg = T.globalPicks(allRows, showElites)
        local k = "global:"
        -- Open by default, without the current-zone tag: this list is every zone.
        local open = header(k, "All quests", false, list and #list or 0, true)
        local head = T.pools.pick and T.pools.pick[n]
        if head and head.tlHeader == k then
            head.tlTip = open and "Click to close this list." or "Click to open this list."
        end
        if open then
            if not list then
                n = n + 1
                local r = T.row("pick", n)
                T.place(r, y, 30)
                r.lvl:Hide()
                r.title:ClearAllPoints()
                r.title:SetPoint("LEFT", r, "LEFT", 6, 0)
                r.title:SetPoint("RIGHT", r, "RIGHT", -4, 0)
                r.title:SetText("|cffaaaaaa" .. tostring(msg) .. "|r")
                r.info:SetText("")
                y = y - 32
            elseif #list == 0 then
                n = n + 1
                local r = T.row("pick", n)
                T.place(r, y, 18)
                r.lvl:Hide()
                r.title:ClearAllPoints()
                r.title:SetPoint("LEFT", r, "LEFT", 6, 0)
                r.title:SetPoint("RIGHT", r, "RIGHT", -4, 0)
                r.title:SetText("|cffaaaaaanothing to pick up right now|r")
                r.info:SetText("")
                y = y - 20
            else
                for i, rec in ipairs(list) do
                    if i > 40 then
                        break
                    end
                    pickRow(rec, i == 1)
                end
            end
        end
        total = list and #list or 0
    else
        local dgPick, dgPickQids = nil, nil
        if T.paintDungeonsPick and QM.Dungeons and QM.Dungeons.collectForLane then
            local okP, resP = pcall(QM.Dungeons.collectForLane, "pick", { logRows = allRows })
            if okP and resP then
                dgPick, dgPickQids = resP, resP.qids
            end
        end
        for _, g in ipairs(groups) do
            local picks = {}
            for _, rec in ipairs(g.recs or {}) do
                if rec.available and not (dgPickQids and dgPickQids[rec.questID]) then
                    picks[#picks + 1] = rec
                end
            end
            total = total + #picks
            if #picks > 0 or g.current then
                local k = T.zoneHeadKey("zone:", g.key, g.zone)
                if header(k, g.zone, g.current, #picks) then
                    if #picks == 0 then
                        n = n + 1
                        local r = T.row("pick", n)
                        T.place(r, y, 18)
                        r.lvl:Hide()
                        r.title:ClearAllPoints()
                        r.title:SetPoint("LEFT", r, "LEFT", 6, 0)
                        r.title:SetPoint("RIGHT", r, "RIGHT", -4, 0)
                        r.title:SetText("|cffaaaaaanothing to pick up here right now|r")
                        r.info:SetText("")
                        y = y - 20
                    end
                    local sections = #picks >= 2 and T.areaBands(picks) or nil
                    if not sections then
                        for i, rec in ipairs(picks) do
                            pickRow(rec, i == 1)
                        end
                    else
                        for _, sec in ipairs(sections) do
                            if sec.scattered then
                                subHeader(sec.label, "Quests whose givers are not near any other giver in this zone.")
                                for _, rec in ipairs(sec.recs) do
                                    pickRow(rec, rec == picks[1])
                                end
                            else
                                subHeader(sec.label, "Quests whose givers stand close together, compared with the usual spacing of givers in this zone.")
                                for _, rec in ipairs(sec.recs) do
                                    local top = y - 1
                                    pickRow(rec, rec == picks[1], true)
                                    areaBar(top, sec.color)
                                end
                            end
                        end
                    end
                end
            end
        end
        -- DUNGEONS group at the bottom of Pick Up, below outdoor zones (unpicked quests only).
        if dgPick and T.paintDungeonsPick then
            local okD, ny, nn, drew, dCount = pcall(T.paintDungeonsPick, y, n, dgPick)
            if okD and drew then
                y, n = ny, nn
            elseif not okD and log then
                log("dungeons pick paint error: " .. tostring(ny))
            end
        end
    end
    T.hideFrom("pick", n)
    c:SetHeight(math.max(10, -y + 4))
    T.syncThumb(T.lanes.pick)
    return total
end

-- Zone labels and Shift-click quest text (0.6.5). Helpers live on NAV.TL.

-- Class, profession or holiday category name for a negative sort id, or nil.
-- Our compiled tables carry no category names. Never invents a label.
function NAV.TL.sortLabel(sortId)
    return nil
end

-- Zone shown on a Questing or Turn In row. Prefers the quest log header the
-- quest sits under. If that is missing, uses our compiled quest zone name. "Unknown zone" when no name is available. Never invents a name.
function NAV.TL.zoneOf(row)
    local name = type(row) == "table" and public(row.zone) or nil
    if type(name) == "string" then
        name = strtrim(name)
        if name ~= "" then
            return name
        end
    end
    local qid = type(row) == "table" and asNumber(row.questID) or nil
    local Own = QM.Data and QM.Data.Own
    if qid and Own and Own.Facts then
        local f = Own.Facts(qid)
        local z = f and ((f.giver and f.giver.uiMapId) or f.questZone) or nil
        local zname = z and ZF.mapName and ZF.mapName(z) or nil
        if type(zname) == "string" and strtrim(zname) ~= "" then
            return strtrim(zname)
        end
    end
    return QUESTLOG_UNKNOWN_ZONE
end

-- Gold collapsible zone header shared by Pick Up, Questing and Turn In.
-- current: show the "current" tag for the player's zone.
-- defaultOpen: if the player has not clicked this header, start it open.
-- When defaultOpen is nil, the player's current zone starts open (Pick Up rule).
function NAV.TL.paintOpenHead(r, k, text, current, count, defaultOpen)
    local T = NAV.TL
    T.bd(r, 0.08, 0.09, 0.11, 1, 0.22, 0.27, 0.32, 1)
    r.lvl:Hide()
    local startsOpen = defaultOpen
    if startsOpen == nil then
        startsOpen = current
    end
    r.tlHeader, r.tlCurrent = k, startsOpen
    local open = T.isOpen(k, startsOpen)
    r.title:ClearAllPoints()
    r.title:SetPoint("LEFT", r, "LEFT", 6, 0)
    r.title:SetPoint("RIGHT", r.info, "LEFT", -4, 0)
    r.title:SetText((open and T.OPEN or T.SHUT) .. " |cffc5d0d8" .. tostring(text) .. "|r")
    r.info:SetTextColor(T.STEEL[1], T.STEEL[2], T.STEEL[3])
    r.info:SetText((current and "current " .. T.DOT .. " " or "") .. tostring(count))
    T.fitRow(r, false)
    r.tlTip = open and "Click to close this zone." or "Click to open this zone."
    return open
end

function NAV.TL.paintZoneHead(r, text, current, count)
    local T = NAV.TL
    T.bd(r, 0.08, 0.09, 0.11, 1, 0.22, 0.27, 0.32, 1)
    r.lvl:Hide()
    r.title:ClearAllPoints()
    r.title:SetPoint("LEFT", r, "LEFT", 6, 0)
    r.title:SetPoint("RIGHT", r.info, "LEFT", -4, 0)
    r.title:SetText("|cffc5d0d8" .. tostring(text) .. "|r")
    r.info:SetTextColor(T.STEEL[1], T.STEEL[2], T.STEEL[3])
    local right = ""
    if current then
        right = "current"
    end
    if count then
        right = (right ~= "" and (right .. " " .. T.DOT .. " ") or "") .. tostring(count)
    end
    r.info:SetText(right)
    T.fitRow(r, false)
    r.tlTip = nil
end

function NAV.TL.showZoneTag(r, name, fromTop)
    local T = NAV.TL
    local fs = r.zoneFs
    if not fs then
        fs = T.fs(r, "GameFontHighlightSmall", 9, 0.62, 0.62, 0.62)
        if fs.SetMaxLines then
            fs:SetMaxLines(1)
        end
        r.zoneFs = fs
    end
    name = tostring(name or QUESTLOG_UNKNOWN_ZONE)
    if ZF.truncate then
        fs:SetText(ZF.truncate(name, 28))
    else
        fs:SetText(name)
    end
    fs:SetTextColor(0.62, 0.62, 0.62)
    fs:ClearAllPoints()
    if r.title then
        fs:SetPoint("TOPLEFT", r.title, "BOTTOMLEFT", 0, -1)
    else
        fs:SetPoint("TOPLEFT", r, "TOPLEFT", 6, -20)
    end
    if r.star and r.star:IsShown() then
        fs:SetPoint("RIGHT", r.star, "LEFT", -2, 0)
    else
        fs:SetPoint("RIGHT", r.info, "LEFT", -4, 0)
    end
    fs:Show()
end

-- Shift + left click (no Ctrl or Alt) on a quest row: show its full text. True when shown.
-- Used by every quest row Questmeister draws: Three Lanes, the stack under the minimap
-- (Lodestar.lua), the zone-grouped quest log (Panel.lua) and the pick list (PickList.lua rows,
-- wrapped by NAV.TL.wrapPickButtons).
function NAV.TL.shiftText(mouseButton, row)
    if mouseButton ~= "LeftButton" or type(row) ~= "table" then
        return false
    end
    if not (IsShiftKeyDown and IsShiftKeyDown()) then
        return false
    end
    if (IsControlKeyDown and IsControlKeyDown()) or (IsAltKeyDown and IsAltKeyDown()) then
        return false
    end
    local r = NAV.TL.textRow(row)
    if not (r and asNumber(r.questID)) then
        return false
    end
    NAV.TL.showQuestText(r)
    return true
end

-- Right-click opens the quest detail card. Plain Shift + left click picks the
-- quest for Guide me, or links it when a chat box is open. Ctrl + Shift + left
-- click opens the Suppress menu. Plain left-click is unchanged.
function NAV.TL.chatBoxOpen()
    if type(ChatEdit_GetActiveWindow) == "function" then
        local ok, w = pcall(ChatEdit_GetActiveWindow)
        if ok and w then
            return true
        end
    end
    -- Only the chat box the player is typing in counts as open. The last-used
    -- chat box stays shown while it is closed, so it must not turn a
    -- shift-click into a chat link instead of the Suppress menu.
    return false
end

-- Shift + left click with a chat box open: put the quest link into chat, as the game does.
function NAV.TL.linkToChat(row)
    local r = NAV.TL.textRow(row)
    local qid = r and asNumber(r.questID)
    if not qid then
        return false
    end
    local link
    if type(GetQuestLink) == "function" then
        local ok, l = pcall(GetQuestLink, qid)
        if ok and type(l) == "string" then
            link = l
        end
    end
    if not link then
        local title = tostring(r.title or ("Quest " .. qid))
        link = "|cffffff00|Hquest:" .. qid .. ":" .. tostring(r.level or 0) .. "|h[" .. title .. "]|h|r"
    end
    if type(ChatEdit_InsertLink) == "function" then
        local ok, done = pcall(ChatEdit_InsertLink, link)
        return ok and done and true or false
    end
    return false
end

local function shiftOnly()
    if not (IsShiftKeyDown and IsShiftKeyDown()) then
        return false
    end
    if (IsControlKeyDown and IsControlKeyDown()) or (IsAltKeyDown and IsAltKeyDown()) then
        return false
    end
    return true
end

local function ctrlShiftOnly()
    if not (IsShiftKeyDown and IsShiftKeyDown()) then
        return false
    end
    if not (IsControlKeyDown and IsControlKeyDown()) then
        return false
    end
    if IsAltKeyDown and IsAltKeyDown() then
        return false
    end
    return true
end

-- Right-click: show the quest detail card (or switch the open card to this quest).
function NAV.TL.rightDetails(mouseButton, row)
    if mouseButton ~= "RightButton" or type(row) ~= "table" then
        return false
    end
    local r = NAV.TL.textRow(row)
    if not (r and asNumber(r.questID)) then
        return false
    end
    NAV.TL.showQuestText(r)
    return true
end

-- Plain Shift + left click with a chat box open: link the quest, and do not pick.
function NAV.TL.shiftLink(mouseButton, row)
    if mouseButton ~= "LeftButton" or type(row) ~= "table" or not shiftOnly() then
        return false
    end
    if not NAV.TL.chatBoxOpen() then
        return false
    end
    NAV.TL.linkToChat(row)
    return true
end

-- Ctrl + Shift + left click: Suppress menu, unless a chat box is open (then link the quest).
-- canSuppress is false where right-click had no Suppress (ready turn-ins).
function NAV.TL.shiftHide(mouseButton, row, canSuppress)
    if mouseButton ~= "LeftButton" or type(row) ~= "table" or not ctrlShiftOnly() then
        return false
    end
    if NAV.TL.chatBoxOpen() then
        NAV.TL.linkToChat(row)
        return true
    end
    if canSuppress == false then
        return false
    end
    if QM.OpenSuppressMenu and QM.OpenSuppressMenu(row) then
        return true
    end
    return false
end

-- The row to read: a ready turn-in wraps its quest log row; a pick-list entry has name, not title.
function NAV.TL.textRow(row)
    if type(row) ~= "table" then
        return nil
    end
    if row.turnin and type(row.row) == "table" and asNumber(row.row.questID) then
        return row.row
    end
    if row.title == nil and row.name ~= nil then
        return { questID = row.questID, title = row.name, level = row.level, isElite = row.isElite }
    end
    return row
end

-- PickList.lua rows (QuestmeisterQuestPick1, 2 ...) get a shift + left click for the quest text in
-- front of their own click. Their own click (select and route) runs for every other click.
NAV.TL.PICK_ROWS = 40
function NAV.TL.wrapPickButtons()
    for n = 1, NAV.TL.PICK_ROWS do
        local b = rawget(_G, "QuestmeisterQuestPick" .. n)
        if type(b) ~= "table" then
            break
        end
        if not b.qmTextWrapped and b.GetScript and b.SetScript then
            local own = b:GetScript("OnClick")
            b.qmTextWrapped = true
            b:SetScript("OnClick", function(self, mouseButton, ...)
                if NAV.TL.shiftLink(mouseButton, self.pickRec) then
                    return
                end
                if QM.GuideMe and QM.GuideMe.onRowClick(mouseButton, self.pickRec) then
                    return
                end
                if NAV.TL.rightDetails(mouseButton, self.pickRec) or NAV.TL.shiftHide(mouseButton, self.pickRec, true) then
                    return
                end
                if own then
                    return own(self, mouseButton, ...)
                end
            end)
        end
    end
    local f = rawget(_G, "QuestmeisterQuestPickFrame")
    if type(f) == "table" and f.HookScript and not f.qmTextHooked then
        f.qmTextHooked = true
        pcall(f.HookScript, f, "OnShow", function()
            NAV.TL.wrapPickButtons()
        end)
    end
end
if hooksecurefunc and type(Questmeister) == "table" then
    for _, fn in ipairs({ "ShowQuestPickList", "RefreshQuestPickList", "SelectQuestPick" }) do
        if type(Questmeister[fn]) == "function" then
            pcall(hooksecurefunc, Questmeister, fn, function()
                NAV.TL.wrapPickButtons()
            end)
        end
    end
end

function NAV.TL.logSlotOf(qid)
    qid = asNumber(qid)
    if not (qid and C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo) then
        return nil
    end
    local n = pcallVal(C_QuestLog.GetNumQuestLogEntries) or 0
    for i = 1, n do
        local info = pcallVal(C_QuestLog.GetInfo, i)
        if type(info) == "table" and not info.isHeader and public(info.questID) == qid then
            return i, info
        end
    end
    return nil
end

function NAV.TL.flattenText(v)
    if type(v) == "string" then
        v = strtrim(v)
        if v ~= "" then
            return v
        end
        return nil
    end
    if type(v) ~= "table" then
        return nil
    end
    local bits = {}
    for i = 1, #v do
        local s = NAV.TL.flattenText(v[i])
        if s then
            bits[#bits + 1] = s
        end
    end
    if #bits > 0 then
        return table.concat(bits, "\n")
    end
    return nil
end

function NAV.TL.altQuestText(qid)
    qid = asNumber(qid)
    if not qid then
        return nil, nil, nil
    end
    -- Our compiled tables: objective text. Quest descriptions are not compiled.
    local Own = QM.Data and QM.Data.Own
    local f = Own and Own.Facts and Own.Facts(qid) or nil
    local objPara = f and NAV.TL.flattenText(f.objectiveLines) or nil
    if objPara then
        return nil, objPara, "Questmeister"
    end
    return nil, nil, nil

end

function NAV.TL.fromLogText(slot, row)
    local prev = (type(GetQuestLogSelection) == "function") and pcallVal(GetQuestLogSelection) or nil
    local prevQ = (C_QuestLog and type(C_QuestLog.GetSelectedQuest) == "function") and pcallVal(C_QuestLog.GetSelectedQuest) or nil
    local function restore()
        if type(SelectQuestLogEntry) == "function" and type(prev) == "number" then
            pcall(SelectQuestLogEntry, prev)
        end
        if prevQ and C_QuestLog and type(C_QuestLog.SetSelectedQuest) == "function" then
            pcall(C_QuestLog.SetSelectedQuest, prevQ)
        end
    end
    if type(SelectQuestLogEntry) == "function" then
        pcall(SelectQuestLogEntry, slot)
    elseif C_QuestLog and type(C_QuestLog.SetSelectedQuest) == "function" and row and row.questID then
        pcall(C_QuestLog.SetSelectedQuest, row.questID)
    end
    local desc, objPara
    if type(GetQuestLogQuestText) == "function" then
        desc, objPara = pcallVal(GetQuestLogQuestText)
        desc, objPara = public(desc), public(objPara)
    end
    restore()
    if type(desc) == "string" then
        desc = strtrim(desc)
        if desc == "" then
            desc = nil
        end
    else
        desc = nil
    end
    if type(objPara) == "string" then
        objPara = strtrim(objPara)
        if objPara == "" then
            objPara = nil
        end
    else
        objPara = nil
    end
    return desc, objPara
end

-- Objectives of a quest in the live log, in the shape formatQuestBody reads, or nil.
function NAV.TL.liveObjectives(qid)
    local list = qid and C_QuestLog and C_QuestLog.GetQuestObjectives and pcallVal(C_QuestLog.GetQuestObjectives, qid)
    if type(list) ~= "table" then
        return nil
    end
    local out = {}
    for _, o in ipairs(list) do
        if type(o) == "table" and public(o.text) then
            out[#out + 1] = { text = public(o.text), finished = public(o.finished), have = public(o.numFulfilled), need = public(o.numRequired) }
        end
    end
    return #out > 0 and out or nil
end

function NAV.TL.formatQuestBody(title, objs, objPara, desc)
    local lines = {}
    if title and title ~= "" then
        lines[#lines + 1] = "|cff87ccff" .. tostring(title) .. "|r"
        lines[#lines + 1] = ""
    end
    if type(objs) == "table" and #objs > 0 then
        lines[#lines + 1] = "|cff87ccffObjectives|r"
        for _, o in ipairs(objs) do
            local text = tostring(o.text or "")
            local mark
            if o.finished then
                mark = "|cff1eff00"
            else
                mark = "|cffffffff"
            end
            local extra = ""
            local a, b = asNumber(o.have), asNumber(o.need)
            if a and b and not string.match(text, "%d+%s*/%s*%d+") then
                extra = string.format(" (%d/%d)", a, b)
            end
            lines[#lines + 1] = mark .. "- " .. text .. extra .. "|r"
        end
        lines[#lines + 1] = ""
    end
    if objPara then
        lines[#lines + 1] = objPara
        lines[#lines + 1] = ""
    end
    if desc then
        lines[#lines + 1] = desc
    end
    return table.concat(lines, "\n")
end

function NAV.TL.questTextBody(row)
    local qid = type(row) == "table" and asNumber(row.questID) or nil
    local slot = type(row) == "table" and asNumber(row.logSlot) or nil
    if not slot and qid then
        slot = NAV.TL.logSlotOf(qid)
    end
    local title = type(row) == "table" and tostring(row.title or "") or ""
    if title == "" and qid then
        local Own = QM.Data and QM.Data.Own
        local f = Own and Own.Facts and Own.Facts(qid) or nil
        title = (f and NAV.TL.flattenText(f.name)) or ""
    end
    if slot then
        -- 1. The live quest log. 0.2.7.4: only when it gives some text; else the data below.
        local desc, objPara = NAV.TL.fromLogText(slot, row)
        local objs = type(row) == "table" and row.objectives or nil
        if type(objs) ~= "table" or #objs == 0 then
            objs = NAV.TL.liveObjectives(qid)
        end
        if desc or objPara or (type(objs) == "table" and #objs > 0) then
            return NAV.TL.formatQuestBody(title, objs, objPara, desc), "log"
        end
    end
    -- 2. Our compiled tables (NAV.TL.altQuestText).
    if qid then
        local desc, objPara, src = NAV.TL.altQuestText(qid)
        if desc or objPara then
            return NAV.TL.formatQuestBody(title, nil, objPara, desc), src or "alt"
        end
    end
    local msg = "No quest text is available."
    if title ~= "" then
        return "|cff87ccff" .. title .. "|r\n\n" .. msg, "none"
    end
    return msg, "none"
end

-- ------------------------------------------------------------------
-- 0.2.7.7 (Dec 13 2026): the shift-click quest text reader, redesigned.
-- 520 wide, height fits the content up to 70% of the screen, then scrolls. It
-- opens beside the Questmeister panel (right, else left) and never covers the
-- lanes. Solid navy body #080E1A, #87CCFF rim, 18 px padding. Header: level
-- badge, quest name 18 px bold #F2F6FA, meta line 12 px #9FB3C8, text source at
-- the far right. Sections: Objectives, Turn in, Rewards (only when there are
-- some), Story. Headings 11 px caps #87CCFF over a hairline. Footer 11 px dim.
-- Data: the live quest log first, then our compiled tables, as in 0.2.7.6.
-- Reading the log's reward lists selects the quest for a moment and puts the
-- old selection back straight away. No Blizzard frame is opened or toggled.
NAV.TL.RD = {
    W = 520, PAD = 12, MAX_H = 0.70, GAP = 10, MARGIN = 6,
    -- 0.2.7.11: always centred over the lanes. Width = lanes width x 0.62,
    -- kept between 400 and 480. Height fits the content, capped at the lanes
    -- height minus 24. Padding 12, 6 px between blocks.
    LANE_FRAC = 0.62, MIN_LANE_W = 400, MAX_LANE_W = 480, LANE_INSET_Y = 12,
    BLOCK_GAP = 6, SEC_ABOVE = 8, SEC_BELOW = 4,
    HEAD_H = 62, FOOT_H = 24, SEC_GAP = 18,
    NAVY = { 0.031, 0.055, 0.102, 1 },
    RIM = { 135 / 255, 204 / 255, 255 / 255 },
    NAME = { 242 / 255, 246 / 255, 250 / 255 },
    META = { 159 / 255, 179 / 255, 200 / 255 },
    STORY = { 214 / 255, 222 / 255, 232 / 255 },
    DIM = { 102 / 255, 112 / 255, 123 / 255 },
    DONE = { 0.55, 0.60, 0.66 },
    GREEN = { 0.12, 1.0, 0.0 },
    FONT = "Fonts\\FRIZQT__.TTF",
    MIN_W = 420,        -- 0.2.7.8: narrowest side placement before centring over the lanes
    LANE_DIM = 0.6,     -- 0.2.7.8: dark overlay alpha that leaves the lanes at 40%
    curW = 520,
}
NAV.TL.RD.INNER = NAV.TL.RD.W - 2 * NAV.TL.RD.PAD
NAV.TL.RD.curInner = NAV.TL.RD.INNER

function NAV.TL.rdFont(fs, size, flags)
    if not pcall(fs.SetFont, fs, NAV.TL.RD.FONT, size, flags or "") then
        pcall(fs.SetFontObject, fs, GameFontHighlightSmall)
    end
    fs:SetJustifyH("LEFT")
    return fs
end

-- Text cleanup: $B is a line break, $N/$n, $C/$c and $R/$r become the player's
-- name, class and race, <...> tokens go, runs of spaces collapse.
function NAV.TL.rdClean(s, keepBreaks)
    if type(s) ~= "string" then
        return nil
    end
    local pname = (UnitName and UnitName("player")) or ""
    local _, pclass = "", ""
    if UnitClass then
        pname = pname or ""
        local a = UnitClass("player")
        pclass = type(a) == "string" and a or ""
    end
    local prace = ""
    if UnitRace then
        local a = UnitRace("player")
        prace = type(a) == "string" and a or ""
    end
    s = s:gsub("\r\n", "\n"):gsub("\r", "\n")
    s = s:gsub("%$[Bb]", "\n")
    s = s:gsub("%$[Nn]", function() return pname end)
    s = s:gsub("%$[Cc]", function() return pclass end)
    s = s:gsub("%$[Rr]", function() return prace end)
    s = s:gsub("<[^<>\n]*>", "")
    local lines = {}
    for line in (s .. "\n"):gmatch("([^\n]*)\n") do
        line = line:gsub("[ \t]+", " ")
        line = strtrim(line)
        lines[#lines + 1] = line
    end
    while #lines > 0 and lines[#lines] == "" do
        table.remove(lines)
    end
    while #lines > 0 and lines[1] == "" do
        table.remove(lines, 1)
    end
    local out = table.concat(lines, "\n")
    if not keepBreaks then
        out = out:gsub("%s*\n%s*", " ")
    end
    if out == "" then
        return nil
    end
    return out
end

-- Story paragraphs: split on line breaks, blank runs collapse.
function NAV.TL.rdParagraphs(s)
    local out = {}
    if type(s) ~= "string" then
        return out
    end
    for para in (s .. "\n"):gmatch("([^\n]*)\n") do
        para = strtrim(para)
        if para ~= "" then
            out[#out + 1] = para
        end
    end
    return out
end

-- Select the quest in the log, read, and put the old selection back at once.
function NAV.TL.rdWithLogSelection(slot, qid, fn)
    local prev = (type(GetQuestLogSelection) == "function") and pcallVal(GetQuestLogSelection) or nil
    local prevQ = (C_QuestLog and type(C_QuestLog.GetSelectedQuest) == "function") and pcallVal(C_QuestLog.GetSelectedQuest) or nil
    if type(SelectQuestLogEntry) == "function" then
        pcall(SelectQuestLogEntry, slot)
    elseif C_QuestLog and type(C_QuestLog.SetSelectedQuest) == "function" and qid then
        pcall(C_QuestLog.SetSelectedQuest, qid)
    end
    local ok, res = pcall(fn)
    if type(SelectQuestLogEntry) == "function" and type(prev) == "number" then
        pcall(SelectQuestLogEntry, prev)
    end
    if prevQ and C_QuestLog and type(C_QuestLog.SetSelectedQuest) == "function" then
        pcall(C_QuestLog.SetSelectedQuest, prevQ)
    end
    if ok then
        return res
    end
    return nil
end

function NAV.TL.rdLogRewards(slot, qid)
    return NAV.TL.rdWithLogSelection(slot, qid, function()
        local r = { items = {} }
        if type(GetQuestLogRewardMoney) == "function" then
            r.money = asNumber(pcallVal(GetQuestLogRewardMoney))
        end
        if type(GetQuestLogRewardXP) == "function" then
            r.xp = asNumber(pcallVal(GetQuestLogRewardXP))
        end
        local function take(n, getter, choice)
            if type(getter) ~= "function" then
                return
            end
            for i = 1, n do
                local name, texture, count, quality = pcallVal(getter, i)
                name = public(name)
                if type(name) == "string" and name ~= "" then
                    r.items[#r.items + 1] = { name = name, icon = texture, count = asNumber(count), quality = asNumber(quality), choice = choice }
                end
            end
        end
        if type(GetNumQuestLogRewards) == "function" then
            take(asNumber(pcallVal(GetNumQuestLogRewards)) or 0, GetQuestLogRewardInfo, false)
        end
        if type(GetNumQuestLogChoices) == "function" then
            take(asNumber(pcallVal(GetNumQuestLogChoices)) or 0, GetQuestLogChoiceInfo, true)
        end
        return r
    end)
end



-- Everything the reader shows, gathered from the log and our compiled tables.
function NAV.TL.readerData(row)
    local T = NAV.TL
    local qid = type(row) == "table" and asNumber(row.questID) or nil
    local Own = QM.Data and QM.Data.Own
    local of = qid and Own and Own.Facts and Own.Facts(qid) or nil
    local d = { qid = qid, objectives = {}, rewards = {} }
    d.title = tostring(row.title or "")
    if d.title == "" and of then
        d.title = T.flattenText(of.name) or ""
    end
    if d.title == "" then
        d.title = qid and ("Quest " .. qid) or "Quest"
    end
    d.level = asNumber(row.level) or (of and asNumber(of.level)) or nil
    d.elite = row.isElite and true or false
    local zone = T.zoneOf(row)
    if type(zone) == "string" and zone ~= "" and zone ~= QUESTLOG_UNKNOWN_ZONE then
        d.zone = zone
    end
    local slot = asNumber(row.logSlot)
    if not slot and qid then
        slot = T.logSlotOf(qid)
    end
    -- text: log, then our compiled tables
    local desc, objPara
    if slot then
        desc, objPara = T.fromLogText(slot, row)
        if desc or objPara then
            d.src, d.srcKey = "Quest log", "log"
        end
    end
    if not (desc or objPara) and qid then
        local ad, ao, asrc = T.altQuestText(qid)
        desc, objPara = ad, ao
        if ad or ao then
            d.src = asrc or "Questmeister"
            d.srcKey = d.src
        end
    end
    d.story = T.rdClean(desc, true)
    d.objPara = T.rdClean(objPara, false)
    -- objectives checklist from the live log
    local objs = type(row.objectives) == "table" and row.objectives or nil
    if (type(objs) ~= "table" or #objs == 0) and slot then
        objs = T.liveObjectives(qid)
    end
    if type(objs) == "table" then
        for _, o in ipairs(objs) do
            local text = T.rdClean(tostring(o.text or ""), false)
            if text then
                d.objectives[#d.objectives + 1] = { text = text, finished = o.finished and true or false, have = asNumber(o.have), need = asNumber(o.need) }
            end
        end
    end
    if not d.src then
        if #d.objectives > 0 then
            d.src, d.srcKey = "Quest log", "log"
        else
            d.src, d.srcKey = "no source", "none"
        end
    end
    -- giver and turn-in NPC names, when our compiled spots carry them
    -- Compiled spots carry NPC ids, not names, so giver and turn-in names stay empty
    -- unless the quest log supplies them.
    if of then
        local tm = type(of.turnIn) == "table" and of.turnIn.uiMapId or nil
        local a = tm and ZF.mapName and ZF.mapName(tm) or nil
        if type(a) == "string" and strtrim(a) ~= "" then
            d.turnArea = strtrim(a)
        end
    end
    -- XP
    d.xp = of and asNumber(of.xp) or nil
    -- rewards: the log's lists when the quest is in the log, else our compiled tables
    if slot then
        local r = T.rdLogRewards(slot, qid)
        if type(r) == "table" then
            d.money = (r.money and r.money > 0) and r.money or nil
            if r.xp and r.xp > 0 then
                d.xp = r.xp
            end
            d.rewards = r.items or {}
        end
    end
    d.inLog = slot ~= nil
    if slot then
        local info = select(2, T.logSlotOf(qid))
        if type(info) == "table" and public(info.isComplete) then
            d.complete = true
        end
        if not d.complete and qid and C_QuestLog and type(C_QuestLog.IsComplete) == "function" then
            d.complete = public(pcallVal(C_QuestLog.IsComplete, qid)) and true or false
        end
        if not d.complete and row.isComplete then
            d.complete = true
        end
    end
    return d
end

function NAV.TL.rdMoney(copper)
    if GetCoinTextureString then
        local ok, s = pcall(GetCoinTextureString, copper)
        if ok and type(s) == "string" then
            return s
        end
    end
    local g = math.floor(copper / 10000)
    local s = math.floor((copper % 10000) / 100)
    local c = copper % 100
    local out = {}
    if g > 0 then out[#out + 1] = g .. "g" end
    if s > 0 then out[#out + 1] = s .. "s" end
    if c > 0 or #out == 0 then out[#out + 1] = c .. "c" end
    return table.concat(out, " ")
end

function NAV.TL.rdQualityColor(q)
    local t = ITEM_QUALITY_COLORS and q and ITEM_QUALITY_COLORS[q]
    if type(t) == "table" and t.r then
        return t.r, t.g, t.b
    end
    return 1, 1, 1
end

-- ------------------------------------------------------------------ frame
function NAV.TL.rdHeading(c, key)
    local T = NAV.TL
    local R = T.RD
    local h = { }
    local spaced = key:gsub("%a", "%1 "):gsub(" $", "")
    h.text = T.rdFont(c:CreateFontString(nil, "OVERLAY"), 11, "OUTLINE")
    h.text:SetText(spaced)
    h.text:SetTextColor(R.RIM[1], R.RIM[2], R.RIM[3])
    h.rule = c:CreateTexture(nil, "ARTWORK")
    h.rule:SetHeight(1)
    h.rule:SetColorTexture(R.RIM[1], R.RIM[2], R.RIM[3], 0.35)
    return h
end

function NAV.TL.ensureReader()
    local T = NAV.TL
    local R = T.RD
    if T.reader then
        return T.reader
    end
    local f = CreateFrame("Frame", "QuestmeisterQuestTextFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    if QM.scaleFrame then
        QM.scaleFrame(f)
    end
    f:SetWidth(R.W)
    f:SetHeight(400)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    -- 0.2.7.11: the reader stays centred over the lanes, so it is not draggable
    f:SetMovable(false)
    f:EnableMouse(true)
    if QM.ApplyNeonChrome then
        QM.ApplyNeonChrome(f, { fill = "solid", state = "idle" })
    else
        T.bd(f, R.NAVY[1], R.NAVY[2], R.NAVY[3], 1, R.RIM[1], R.RIM[2], R.RIM[3], 1, 2)
    end
    -- solid navy body, fully opaque, under the rim
    f.navy = f:CreateTexture(nil, "BACKGROUND", nil, 2)
    f.navy:SetPoint("TOPLEFT", f, "TOPLEFT", 3, -3)
    f.navy:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -3, 3)
    f.navy:SetColorTexture(R.NAVY[1], R.NAVY[2], R.NAVY[3], 1)
    if type(UISpecialFrames) == "table" then
        tinsert(UISpecialFrames, "QuestmeisterQuestTextFrame")
    end
    -- header
    f.lvl = T.levelBox(f)
    f.lvl:SetPoint("TOPLEFT", f, "TOPLEFT", R.PAD, -R.PAD - 2)
    f.head = T.rdFont(f:CreateFontString(nil, "OVERLAY"), 15, "OUTLINE")
    f.head:SetPoint("LEFT", f.lvl, "RIGHT", 8, 0)
    f.head:SetPoint("RIGHT", f, "RIGHT", -36, 0)
    if f.head.SetMaxLines then
        f.head:SetMaxLines(1)
    end
    f.head:SetTextColor(R.NAME[1], R.NAME[2], R.NAME[3])
    f.meta = T.rdFont(f:CreateFontString(nil, "OVERLAY"), 11, "")
    -- 0.2.7.11: at-a-glance line under the meta line, at most two lines
    f.glance = T.rdFont(f:CreateFontString(nil, "OVERLAY"), 12, "")
    f.glance:SetPoint("TOPLEFT", f.meta, "BOTTOMLEFT", 0, -4)
    f.glance:SetPoint("RIGHT", f, "RIGHT", -R.PAD, 0)
    if f.glance.SetWordWrap then
        f.glance:SetWordWrap(true)
    end
    -- 0.2.7.32: the summary is shown in full, word-wrapped, with no line cap.
    if f.glance.SetMaxLines then
        f.glance:SetMaxLines(0)
    end
    pcall(f.glance.SetSpacing, f.glance, 2)
    f.glance:SetTextColor(R.NAME[1], R.NAME[2], R.NAME[3])
    -- 0.2.7.11: progress pill on the right of the header, only in the log
    local pill = CreateFrame("Frame", nil, f, BackdropTemplateMixin and "BackdropTemplate" or nil)
    pill:SetSize(44, 18)
    pill:SetPoint("TOPRIGHT", f, "TOPRIGHT", -36, -R.PAD)
    T.bd(pill, 0.06, 0.09, 0.14, 1, R.META[1], R.META[2], R.META[3], 0.8)
    pill.text = T.rdFont(pill:CreateFontString(nil, "OVERLAY"), 11, "OUTLINE")
    pill.text:SetPoint("CENTER", pill, "CENTER", 0, 0)
    pill.text:SetJustifyH("CENTER")
    pill:Hide()
    f.pill = pill
    f.meta:SetPoint("TOPLEFT", f, "TOPLEFT", R.PAD, -R.PAD - 26)
    f.meta:SetPoint("RIGHT", f, "RIGHT", -110, 0)
    if f.meta.SetMaxLines then
        f.meta:SetMaxLines(1)
    end
    f.meta:SetTextColor(R.META[1], R.META[2], R.META[3])
    f.src = T.rdFont(f:CreateFontString(nil, "OVERLAY"), 10, "")
    f.src:SetPoint("TOPRIGHT", f, "TOPRIGHT", -R.PAD, -R.PAD - 20)
    f.src:SetJustifyH("RIGHT")
    f.src:SetTextColor(R.DIM[1], R.DIM[2], R.DIM[3])
    f.sub = f.src -- 0.2.7.6 name kept for anything that reads it
    f.headRule = f:CreateTexture(nil, "ARTWORK")
    f.headRule:SetHeight(1)
    f.headRule:SetPoint("TOPLEFT", f, "TOPLEFT", R.PAD, -R.HEAD_H + 4)
    f.headRule:SetPoint("TOPRIGHT", f, "TOPRIGHT", -R.PAD, -R.HEAD_H + 4)
    f.headRule:SetColorTexture(R.RIM[1], R.RIM[2], R.RIM[3], 0.25)
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, -2)
    close:SetScript("OnClick", function()
        f:Hide()
    end)
    -- scroll area
    local sf = CreateFrame("ScrollFrame", "QuestmeisterQuestTextScroll", f)
    sf:EnableMouse(true)
    sf:EnableMouseWheel(true)
    sf:SetPoint("TOPLEFT", f, "TOPLEFT", R.PAD, -R.HEAD_H)
    sf:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -R.PAD, R.FOOT_H)
    local c = CreateFrame("Frame", nil, sf)
    c:SetWidth(R.INNER)
    c:SetHeight(10)
    sf:SetScrollChild(c)
    f.scroll, f.bodyChild = sf, c
    -- 4 px #87CCFF scroll bar at 50% alpha
    local track = CreateFrame("Frame", nil, f)
    track:SetWidth(4)
    track:SetPoint("TOPRIGHT", sf, "TOPRIGHT", R.PAD - 8, 0)
    track:SetPoint("BOTTOMRIGHT", sf, "BOTTOMRIGHT", R.PAD - 8, 0)
    track.thumb = track:CreateTexture(nil, "ARTWORK")
    track.thumb:SetColorTexture(R.RIM[1], R.RIM[2], R.RIM[3], 0.5)
    track.thumb:SetWidth(4)
    track:Hide()
    f.bar = track
    -- soft 12 px fades at the top and bottom edges, only while more can scroll
    local function fade(top)
        local tx = f:CreateTexture(nil, "OVERLAY", nil, 1)
        tx:SetHeight(12)
        tx:SetPoint(top and "TOPLEFT" or "BOTTOMLEFT", sf, top and "TOPLEFT" or "BOTTOMLEFT", 0, 0)
        tx:SetPoint(top and "TOPRIGHT" or "BOTTOMRIGHT", sf, top and "TOPRIGHT" or "BOTTOMRIGHT", 0, 0)
        tx:SetColorTexture(R.NAVY[1], R.NAVY[2], R.NAVY[3], 1)
        local n = R.NAVY
        if tx.SetGradientAlpha then
            pcall(tx.SetGradientAlpha, tx, "VERTICAL", n[1], n[2], n[3], top and 0 or 1, n[1], n[2], n[3], top and 1 or 0)
        elseif tx.SetGradient and CreateColor then
            pcall(tx.SetGradient, tx, "VERTICAL", CreateColor(n[1], n[2], n[3], top and 0 or 1), CreateColor(n[1], n[2], n[3], top and 1 or 0))
        end
        tx:Hide()
        return tx
    end
    f.fadeTop, f.fadeBottom = fade(true), fade(false)
    local function wheel(_, delta)
        local cur = sf:GetVerticalScroll() or 0
        local maxs = T.rdScrollRange()
        sf:SetVerticalScroll(math.min(maxs, math.max(0, cur - (delta or 0) * 36)))
        T.rdSyncScroll()
    end
    sf:SetScript("OnMouseWheel", wheel)
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", wheel)
    -- footer
    f.foot = T.rdFont(f:CreateFontString(nil, "OVERLAY"), 10, "")
    f.foot:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", R.PAD, 8)
    f.foot:SetTextColor(R.DIM[1], R.DIM[2], R.DIM[3])
    f.foot:SetText("Esc to close  " .. T.DOT .. "  Right-click another quest to switch")
    -- content pools
    f.heads, f.objs, f.paras, f.items = {}, {}, {}, {}
    f.turn = T.rdFont(c:CreateFontString(nil, "OVERLAY"), 12, "")
    pcall(f.turn.SetSpacing, f.turn, 2)
    f.turn:SetWidth(R.INNER)
    if f.turn.SetWordWrap then
        f.turn:SetWordWrap(true)
    end
    f.rew = T.rdFont(c:CreateFontString(nil, "OVERLAY"), 12, "")
    f.none = {}
    f:SetScript("OnHide", function()
        T.rdDimLanes(false)
    end)
    f:Hide()
    T.reader = f
    return f
end

-- 0.2.7.8: set the reader width and re-flow the text to it.
function NAV.TL.rdSetWidth(w)
    local T = NAV.TL
    local R = T.RD
    local f = T.reader
    w = math.floor(w + 0.5)
    R.curW = w
    R.curInner = w - 2 * R.PAD
    f:SetWidth(w)
    f.bodyChild:SetWidth(R.curInner)
    f.turn:SetWidth(R.curInner)
    for _, p in pairs(f.paras) do
        p:SetWidth(R.curInner)
    end
    for _, n in pairs(f.none) do
        pcall(n.SetWidth, n, R.curInner)
    end
end

-- 0.2.7.8: dark overlay over our own lane area, leaving the lanes at 40%.
-- Only Questmeister's own frames are touched.
function NAV.TL.rdDimLanes(on)
    local T = NAV.TL
    local R = T.RD
    local panel = T.frame
    if not panel then
        return
    end
    local ov = T.rdOverlay
    if on and not ov then
        ov = CreateFrame("Frame", nil, panel)
        -- 0.2.7.9: a click on the dimmed overlay closes the reader and
        -- does not reach the lanes below it.
        ov:EnableMouse(true)
        ov:SetScript("OnMouseDown", function()
            if T.reader then
                T.reader:Hide()
            end
        end)
        local l1 = T.lanes and T.lanes.pick
        local l3 = T.lanes and T.lanes.turn
        if l1 and l3 then
            ov:SetPoint("TOPLEFT", l1, "TOPLEFT", 0, 0)
            ov:SetPoint("BOTTOMRIGHT", l3, "BOTTOMRIGHT", 0, 0)
        else
            ov:SetPoint("TOPLEFT", panel, "TOPLEFT", 14, T.TOP)
            ov:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -14, T.FOOT)
        end
        ov.tex = ov:CreateTexture(nil, "OVERLAY", nil, 7)
        ov.tex:SetAllPoints(ov)
        ov.tex:SetColorTexture(0, 0, 0, R.LANE_DIM)
        ov:SetFrameLevel((panel:GetFrameLevel() or 1) + 20)
        ov:Hide()
        T.rdOverlay = ov
    end
    if ov then
        ov:SetShown(on and true or false)
    end
end

function NAV.TL.rdScrollRange()
    local f = NAV.TL.reader
    if not f then
        return 0
    end
    local sf, c = f.scroll, f.bodyChild
    if sf.GetVerticalScrollRange then
        local m = sf:GetVerticalScrollRange()
        if type(m) == "number" and m > 0 then
            return m
        end
    end
    return math.max(0, (c:GetHeight() or 0) - (sf:GetHeight() or 0))
end

function NAV.TL.rdSyncScroll()
    local f = NAV.TL.reader
    if not f then
        return
    end
    local sf = f.scroll
    local maxs = NAV.TL.rdScrollRange()
    local cur = sf:GetVerticalScroll() or 0
    local view = sf:GetHeight() or 0
    if maxs <= 1 then
        f.bar:Hide()
        f.fadeTop:Hide()
        f.fadeBottom:Hide()
        return
    end
    f.bar:Show()
    local trackH = f.bar:GetHeight() or view
    local thumbH = math.max(16, math.min(trackH, view / (view + maxs) * trackH))
    f.bar.thumb:SetHeight(thumbH)
    f.bar.thumb:ClearAllPoints()
    f.bar.thumb:SetPoint("TOP", f.bar, "TOP", 0, -(cur / maxs) * (trackH - thumbH))
    f.fadeTop:SetShown(cur > 1)
    f.fadeBottom:SetShown(cur < maxs - 1)
end

-- pooled rows
function NAV.TL.rdObjRow(i)
    local f = NAV.TL.reader
    local R = NAV.TL.RD
    local o = f.objs[i]
    if o then
        return o
    end
    local c = f.bodyChild
    o = {}
    o.box = c:CreateTexture(nil, "ARTWORK")
    o.box:SetSize(12, 12)
    o.box:SetColorTexture(R.META[1], R.META[2], R.META[3], 0.9)
    o.boxIn = c:CreateTexture(nil, "ARTWORK", nil, 1)
    o.boxIn:SetSize(8, 8)
    o.boxIn:SetColorTexture(R.NAVY[1], R.NAVY[2], R.NAVY[3], 1)
    o.check = NAV.TL.rdFont(c:CreateFontString(nil, "OVERLAY"), 14, "OUTLINE")
    -- 0.2.7.11: the check mark glyph is not in the WoW font; use the check texture
    o.check:SetText("|TInterface\\Buttons\\UI-CheckBox-Check:16:16|t")
    o.check:SetTextColor(R.GREEN[1], R.GREEN[2], R.GREEN[3])
    o.prog = NAV.TL.rdFont(c:CreateFontString(nil, "OVERLAY"), 14, "OUTLINE")
    o.prog:SetJustifyH("RIGHT")
    o.prog:SetTextColor(1, 1, 1)
    o.text = NAV.TL.rdFont(c:CreateFontString(nil, "OVERLAY"), 12, "")
    pcall(o.text.SetSpacing, o.text, 2)
    if o.text.SetWordWrap then
        o.text:SetWordWrap(true)
    end
    f.objs[i] = o
    return o
end

function NAV.TL.rdPara(i)
    local f = NAV.TL.reader
    local p = f.paras[i]
    if p then
        return p
    end
    p = NAV.TL.rdFont(f.bodyChild:CreateFontString(nil, "OVERLAY"), 12, "")
    p:SetWidth(NAV.TL.RD.curInner or NAV.TL.RD.INNER)
    if p.SetWordWrap then
        p:SetWordWrap(true)
    end
    pcall(p.SetSpacing, p, 2)
    p:SetTextColor(NAV.TL.RD.NAME[1], NAV.TL.RD.STORY[2], NAV.TL.RD.STORY[3])
    f.paras[i] = p
    return p
end

function NAV.TL.rdNone(key)
    local f = NAV.TL.reader
    local n = f.none[key]
    if n then
        return n
    end
    n = NAV.TL.rdFont(f.bodyChild:CreateFontString(nil, "OVERLAY"), 12, "")
    n:SetTextColor(NAV.TL.RD.DIM[1], NAV.TL.RD.DIM[2], NAV.TL.RD.DIM[3])
    f.none[key] = n
    return n
end

function NAV.TL.rdItem(i)
    local f = NAV.TL.reader
    local it = f.items[i]
    if it then
        return it
    end
    local c = f.bodyChild
    it = {}
    it.icon = c:CreateTexture(nil, "ARTWORK")
    it.icon:SetSize(28, 28)
    it.name = NAV.TL.rdFont(c:CreateFontString(nil, "OVERLAY"), 12, "")
    it.tag = NAV.TL.rdFont(c:CreateFontString(nil, "OVERLAY"), 11, "")
    it.tag:SetTextColor(NAV.TL.RD.META[1], NAV.TL.RD.META[2], NAV.TL.RD.META[3])
    f.items[i] = it
    return it
end

local function rdHideAll(list)
    for _, x in pairs(list) do
        if x.Hide then
            x:Hide()
        else
            for _, k in ipairs({ "box", "boxIn", "check", "prog", "text", "rule", "icon", "name", "tag" }) do
                if x[k] then
                    x[k]:Hide()
                end
            end
        end
    end
end

function NAV.TL.layoutReader(d)
    local T = NAV.TL
    local R = T.RD
    local f = T.reader
    if not (f and d) then
        return
    end
    local c = f.bodyChild
    T.rdChooseWidth()
    rdHideAll(f.heads)
    rdHideAll(f.objs)
    rdHideAll(f.paras)
    rdHideAll(f.items)
    rdHideAll(f.none)
    f.turn:Hide()
    f.rew:Hide()
    local y = 0
    local firstHead = true
    local function heading(key, label)
        -- 0.2.7.11: 8 px above each heading (none above the first), 4 px below
        if not firstHead then
            y = y - R.SEC_ABOVE
        end
        firstHead = false
        local h = f.heads[key]
        if not h then
            h = T.rdHeading(c, label)
            f.heads[key] = h
        end
        h.text:ClearAllPoints()
        h.text:SetPoint("TOPLEFT", c, "TOPLEFT", 0, y)
        h.text:Show()
        h.rule:ClearAllPoints()
        h.rule:SetPoint("TOPLEFT", c, "TOPLEFT", 0, y - 14)
        h.rule:SetPoint("TOPRIGHT", c, "TOPRIGHT", 0, y - 14)
        h.rule:Show()
        y = y - 15 - R.SEC_BELOW
    end
    local function dimLine(key, text)
        local n = T.rdNone(key)
        n:ClearAllPoints()
        n:SetPoint("TOPLEFT", c, "TOPLEFT", 0, y)
        n:SetText(text)
        n:Show()
        y = y - ((n.GetStringHeight and n:GetStringHeight()) or 13) - 4
    end
    local srcName = d.src == "no source" and "the quest log or Questmeister data" or d.src
    -- 1. Objectives
    heading("obj", "OBJECTIVES")
    if #d.objectives > 0 then
        for i, o in ipairs(d.objectives) do
            local w = T.rdObjRow(i)
            w.box:ClearAllPoints()
            w.box:SetPoint("TOPLEFT", c, "TOPLEFT", 1, y - 2)
            w.boxIn:ClearAllPoints()
            w.boxIn:SetPoint("CENTER", w.box, "CENTER", 0, 0)
            w.check:ClearAllPoints()
            w.check:SetPoint("CENTER", w.box, "CENTER", 1, 0)
            if o.finished then
                w.box:Hide()
                w.boxIn:Hide()
                w.check:Show()
            else
                w.box:Show()
                w.boxIn:Show()
                w.check:Hide()
            end
            local prog = ""
            local a, b = o.have, o.need
            if not (a and b) then
                local ta, tb = o.text:match("(%d+)%s*/%s*(%d+)")
                a, b = tonumber(ta), tonumber(tb)
            end
            if a and b and b > 0 then
                prog = a .. "/" .. b
            end
            w.prog:ClearAllPoints()
            w.prog:SetPoint("TOPRIGHT", c, "TOPRIGHT", -8, y)
            w.prog:SetText(prog)
            w.prog:SetShown(prog ~= "")
            w.text:ClearAllPoints()
            w.text:SetPoint("TOPLEFT", c, "TOPLEFT", 22, y)
            w.text:SetPoint("RIGHT", c, "RIGHT", prog ~= "" and -64 or -4, 0)
            local txt = o.text
            if prog ~= "" then
                txt = txt:gsub("%s*:?%s*%d+%s*/%s*%d+%s*$", "")
            end
            w.text:SetText(txt)
            if o.finished then
                w.text:SetTextColor(R.DONE[1], R.DONE[2], R.DONE[3])
            else
                w.text:SetTextColor(1, 1, 1)
            end
            w.text:Show()
            y = y - math.max(18, ((w.text.GetStringHeight and w.text:GetStringHeight()) or 14) + 8)
        end
    elseif d.objPara then
        local p = T.rdNone("objpara")
        p:ClearAllPoints()
        p:SetPoint("TOPLEFT", c, "TOPLEFT", 0, y)
        p:SetPoint("RIGHT", c, "RIGHT", 0, 0)
        if p.SetWordWrap then
            p:SetWordWrap(true)
        end
        p:SetText(d.objPara)
        p:SetTextColor(1, 1, 1)
        pcall(p.SetSpacing, p, 2)
        p:Show()
        y = y - ((p.GetStringHeight and p:GetStringHeight()) or 14) - 8
    else
        dimLine("obj", "No objectives from " .. srcName)
    end
    -- 2. Turn in
    heading("turn", "TURN IN")
    if d.turnName or d.turnArea then
        -- 0.2.7.32: "Return to" only when the turn-in NPC is the quest giver.
        local verb = "Deliver to "
        if not d.turnName or (d.giver and strtrim(tostring(d.giver)):lower() == strtrim(tostring(d.turnName)):lower()) then
            verb = "Return to "
        end
        local line = verb .. (d.turnName or d.turnArea)
        if d.turnName and d.turnArea then
            line = line .. ", " .. d.turnArea
        end
        f.turn:ClearAllPoints()
        f.turn:SetPoint("TOPLEFT", c, "TOPLEFT", 0, y)
        f.turn:SetText(line)
        f.turn:SetTextColor(1, 1, 1)
        f.turn:Show()
        y = y - math.max(18, ((f.turn.GetStringHeight and f.turn:GetStringHeight()) or 14) + 8)
    else
        dimLine("turn", "No turn-in NPC in Questmeister data")
    end
    -- 3. Rewards (skipped when there are none)
    local hasRew = d.money or (d.xp and d.xp > 0) or #d.rewards > 0
    if hasRew then
        heading("rew", "REWARDS")
        local bits = {}
        if d.money then
            bits[#bits + 1] = T.rdMoney(d.money)
        end
        if d.xp and d.xp > 0 then
            bits[#bits + 1] = NAV.comma(math.floor(d.xp)) .. " XP"
        end
        if #bits > 0 then
            f.rew:ClearAllPoints()
            f.rew:SetPoint("TOPLEFT", c, "TOPLEFT", 0, y)
            f.rew:SetText(table.concat(bits, "   "))
            f.rew:SetTextColor(1, 1, 1)
            f.rew:Show()
            -- 0.2.7.8: XP or money only: just that line, no blank item space under it
            y = y - math.max(18, ((f.rew.GetStringHeight and f.rew:GetStringHeight()) or 14) + 8)
        end
        for i, it in ipairs(d.rewards) do
            local w = T.rdItem(i)
            w.icon:ClearAllPoints()
            w.icon:SetPoint("TOPLEFT", c, "TOPLEFT", 0, y)
            w.icon:SetTexture(it.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
            w.icon:Show()
            w.name:ClearAllPoints()
            w.name:SetPoint("LEFT", w.icon, "RIGHT", 8, it.choice and 6 or 0)
            local nm = it.name .. ((it.count and it.count > 1) and (" x" .. it.count) or "")
            w.name:SetText(nm)
            w.name:SetTextColor(T.rdQualityColor(it.quality))
            w.name:Show()
            w.tag:ClearAllPoints()
            w.tag:SetPoint("TOPLEFT", w.icon, "TOPRIGHT", 8, -17)
            w.tag:SetText(it.choice and "Choice of reward" or "")
            w.tag:SetShown(it.choice and true or false)
            y = y - 34
        end
    end
    -- 4. Story
    -- 0.2.7.11: no story text, no STORY section
    local paras = T.rdParagraphs(d.story)
    if #paras > 0 then
        heading("story", "STORY")
        for i, para in ipairs(paras) do
            local p = T.rdPara(i)
            p:ClearAllPoints()
            p:SetPoint("TOPLEFT", c, "TOPLEFT", 0, y)
            p:SetText(para)
            p:Show()
            y = y - ((p.GetStringHeight and p:GetStringHeight()) or 14) - 8
        end
        y = y + 6
    end
    local contentH = -y + R.BLOCK_GAP
    c:SetHeight(math.max(10, contentH))
    -- 0.2.7.11: height fits the content, capped at the lanes height minus 24
    T.rdLayoutHeader()
    local _, lanesH = T.rdLanesSize()
    local maxH = math.max(80, lanesH - 2 * R.LANE_INSET_Y)
    local want = (f.rdHeadH or R.HEAD_H) + contentH + R.FOOT_H
    f:SetHeight(math.min(want, maxH))
    f.rdWantH, f.rdMaxH = want, maxH
    f.scroll:SetVerticalScroll(0)
    T.rdPlaceReader()
    T.rdSyncScroll()
end

-- 0.2.7.11: lanes area size in the panel's own units.
function NAV.TL.rdLanesSize()
    local T = NAV.TL
    local panel = T.frame
    local lw = 3 * T.COLW + 2 * T.GAP
    local lh
    local l1 = T.lanes and T.lanes.pick
    if l1 and l1.GetHeight then
        local h = l1:GetHeight()
        if type(h) == "number" and h > 40 then
            lh = h
        end
    end
    if not lh then
        local ph = (panel and panel.GetHeight and panel:GetHeight()) or T.H
        lh = ph + T.TOP - T.FOOT
    end
    return lw, lh
end

-- 0.2.7.11: width = lanes width x 0.62, kept between 400 and 480.
function NAV.TL.rdChooseWidth()
    local T = NAV.TL
    local R = T.RD
    local lw = T.rdLanesSize()
    local w = math.floor(lw * R.LANE_FRAC + 0.5)
    w = math.max(R.MIN_LANE_W, math.min(R.MAX_LANE_W, w))
    if w > lw - 8 then
        w = math.max(120, lw - 8)
    end
    R.plan = { w = w, side = "center" }
    T.rdSetWidth(w)
    return R.plan
end

-- 0.2.7.32: cut the meta line with "..." only when it passes the panel's inner right edge.
function NAV.TL.rdFitMeta()
    local T = NAV.TL
    local R = T.RD
    local f = T.reader
    if not (f and f.meta and f.GetWidth) then
        return
    end
    local full = f.metaFull
    if type(full) ~= "string" then
        return
    end
    f.meta:SetText(full)
    local maxW = (f:GetWidth() or R.W) - 2 * R.PAD
    if not (f.meta.GetStringWidth and maxW > 0) then
        return
    end
    pcall(f.meta.SetWordWrap, f.meta, false)
    local ok, w = pcall(f.meta.GetStringWidth, f.meta)
    if not ok or type(w) ~= "number" or w <= maxW then
        return
    end
    local t = full
    while #t > 0 do
        t = t:sub(1, #t - 1)
        -- keep UTF-8 sequences whole
        while #t > 0 do
            local b = t:byte(#t)
            if b >= 128 and b < 192 then
                t = t:sub(1, #t - 1)
            else
                break
            end
        end
        -- drop the lead byte of a sequence that lost its tail
        if #t > 0 and t:byte(#t) >= 192 then
            t = t:sub(1, #t - 1)
        end
        f.meta:SetText((t:gsub("%s+$", "")) .. "...")
        local ok2, w2 = pcall(f.meta.GetStringWidth, f.meta)
        if ok2 and type(w2) == "number" and w2 <= maxW then
            return
        end
    end
end

-- Header height: name, meta, and the at-a-glance line (0 to 2 lines).
function NAV.TL.rdLayoutHeader()
    local T = NAV.TL
    local R = T.RD
    local f = T.reader
    if not f then
        return
    end
    local top = R.PAD
    local nameH = 18
    local metaH = 14
    local y = top + nameH + 2
    f.meta:ClearAllPoints()
    f.meta:SetPoint("TOPLEFT", f, "TOPLEFT", R.PAD, -y)
    local rightPad = 36
    if f.pill and f.pill:IsShown() then
        rightPad = 36 + 44 + 6
    end
    f.head:ClearAllPoints()
    f.head:SetPoint("LEFT", f.lvl, "RIGHT", 8, 0)
    f.head:SetPoint("RIGHT", f, "RIGHT", -rightPad, 0)
    -- 0.2.7.32: the meta line uses the full inner width.
    f.meta:SetPoint("RIGHT", f, "RIGHT", -R.PAD, 0)
    -- 0.2.7.32: the source tag ("Quest log") sits left of the progress box, centred with it.
    f.src:ClearAllPoints()
    if f.pill and f.pill:IsShown() then
        f.src:SetPoint("RIGHT", f.pill, "LEFT", -6, 0)
    else
        f.src:SetPoint("RIGHT", f, "RIGHT", -36, 0)
        f.src:SetPoint("TOP", f, "TOP", 0, -(R.PAD + 9))
    end
    T.rdFitMeta()
    -- 0.2.7.32: stack by measured height, 8 px between blocks.
    metaH = math.max(metaH, (f.meta.GetStringHeight and f.meta:GetStringHeight()) or 0)
    y = y + metaH
    local gh = 0
    if f.glance and f.glance:IsShown() and (f.glance:GetText() or "") ~= "" then
        f.glance:ClearAllPoints()
        f.glance:SetPoint("TOPLEFT", f, "TOPLEFT", R.PAD, -(y + 8))
        f.glance:SetPoint("RIGHT", f, "RIGHT", -R.PAD, 0)
        gh = (f.glance.GetStringHeight and f.glance:GetStringHeight()) or 14
        gh = math.max(14, gh)
        y = y + 8 + gh
    end
    local headH = y + R.BLOCK_GAP
    f.rdHeadH = headH
    if f.headRule then
        f.headRule:ClearAllPoints()
        f.headRule:SetPoint("TOPLEFT", f, "TOPLEFT", R.PAD, -(headH - 2))
        f.headRule:SetPoint("TOPRIGHT", f, "TOPRIGHT", -R.PAD, -(headH - 2))
    end
    f.scroll:ClearAllPoints()
    f.scroll:SetPoint("TOPLEFT", f, "TOPLEFT", R.PAD, -headH)
    f.scroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -R.PAD, R.FOOT_H)
end

-- 0.2.7.11: always centred over the three lanes, inside the Questmeister frame,
-- with the lanes dimmed to 40%. Parented to the panel so it follows size and scale.
-- Three Lanes opens or closes while the card is up: place the card again.
function NAV.TL.rdHookLanesShown()
    local T = NAV.TL
    local panel = T.frame
    if not panel or panel.rdShownHooked or not panel.HookScript then
        return
    end
    panel.rdShownHooked = true
    local function again()
        local f = T.reader
        if f and f:IsShown() then
            T.rdPlaceReader()
        end
    end
    pcall(panel.HookScript, panel, "OnShow", again)
    pcall(panel.HookScript, panel, "OnHide", again)
end

function NAV.TL.rdPlaceReader()
    local T = NAV.TL
    local f = T.reader
    local panel = T.frame
    if not f then
        return
    end
    T.rdHookLanesShown()
    -- Three Lanes closed (or not built yet): the card stands on its own, centred on the screen.
    if not (panel and panel:IsShown()) then
        if f:GetParent() ~= UIParent and f.SetParent then
            f:SetParent(UIParent)
        end
        f:SetClampedToScreen(true)
        f:ClearAllPoints()
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
        if f.SetFrameStrata then
            f:SetFrameStrata("FULLSCREEN_DIALOG")
        end
        f.rdSide = "center"
        T.rdDimLanes(false)
        return
    end
    if f:GetParent() ~= panel and f.SetParent then
        f:SetParent(panel)
    end
    f:SetClampedToScreen(false)
    local l1 = T.lanes and T.lanes.pick
    local l3 = T.lanes and T.lanes.turn
    f:ClearAllPoints()
    if l1 and l3 then
        -- centre of the lanes area: between the left edge of Pick Up and the right edge of Turn In
        f:SetPoint("CENTER", l1, "TOPLEFT", 0, 0)
        -- that anchors the reader centre to the lanes' top-left; offset to the middle
        local lw, lh = T.rdLanesSize()
        f:ClearAllPoints()
        f:SetPoint("CENTER", l1, "TOPLEFT", lw / 2, -lh / 2)
    else
        f:SetPoint("CENTER", panel, "CENTER", 0, 0)
    end
    if f.SetFrameLevel then
        local ov = T.rdOverlay
        local base = (ov and ov.GetFrameLevel and ov:GetFrameLevel()) or ((panel:GetFrameLevel() or 1) + 20)
        f:SetFrameLevel(base + 5)
    end
    f.rdSide = "center"
    T.rdDimLanes(f:IsShown() and true or false)
    T.rdHookPanel()
end

-- Recompute size and position when the main frame changes size or scale.
function NAV.TL.rdHookPanel()
    local T = NAV.TL
    local panel = T.frame
    if not panel or panel.rdHooked then
        return
    end
    panel.rdHooked = true
    local function refresh()
        local f = T.reader
        if f and f:IsShown() and T.lastText and T.lastText.data then
            T.layoutReader(T.lastText.data)
        end
    end
    if panel.HookScript then
        pcall(panel.HookScript, panel, "OnSizeChanged", refresh)
    end
    if hooksecurefunc and panel.SetScale then
        pcall(hooksecurefunc, panel, "SetScale", refresh)
    end
    if hooksecurefunc and type(T.applyFoot) == "function" then
        pcall(hooksecurefunc, T, "applyFoot", refresh)
    end
end


-- 0.2.7.32: normalise for comparison: no colour codes, no trailing count, collapsed
-- spaces, trimmed, lower case.
function NAV.TL.rdNorm(s)
    s = tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    s = s:gsub("%s*:?%s*%d+%s*/%s*%d+%s*$", "")
    s = s:gsub("%s+", " ")
    s = strtrim(s)
    return s:lower()
end

-- 0.2.7.32: true when the summary text matches an objective's text, or one contains
-- the other.
function NAV.TL.rdSummaryRepeats(d, glance)
    local T = NAV.TL
    local g = T.rdNorm(glance)
    if g == "" then
        return false
    end
    local cands = {}
    for _, o in ipairs(d.objectives or {}) do
        cands[#cands + 1] = T.rdNorm(o.text)
    end
    if #cands == 0 and type(d.objPara) == "string" then
        cands[#cands + 1] = T.rdNorm(d.objPara)
    end
    for _, c in ipairs(cands) do
        if c ~= "" and (g:find(c, 1, true) or c:find(g, 1, true)) then
            return true
        end
    end
    return false
end

-- 0.2.7.11: "<objective summary> \194\183 turn in to <NPC>, <zone>". The turn-in part
-- is left out when the NPC is not known.
function NAV.TL.rdGlanceText(d)
    local T = NAV.TL
    local bits = {}
    for _, o in ipairs(d.objectives or {}) do
        local txt = tostring(o.text or "")
        txt = txt:gsub("%s*:?%s*%d+%s*/%s*%d+%s*$", "")
        txt = strtrim(txt)
        if txt ~= "" then
            bits[#bits + 1] = txt
        end
    end
    local summary = table.concat(bits, ", ")
    if summary == "" and type(d.objPara) == "string" then
        summary = strtrim(d.objPara:gsub("\n.*", ""))
    end
    if summary == "" and d.title then
        summary = d.title
    end
    local out = summary
    if d.turnName and d.turnName ~= "" then
        local place = d.turnArea or d.zone
        local tail = "turn in to " .. d.turnName
        if place and place ~= "" then
            tail = tail .. ", " .. place
        end
        out = (out ~= "" and (out .. " " .. T.DOT .. " ") or "") .. tail
    end
    if out == "" then
        return nil
    end
    return out
end

function NAV.TL.rdProgressCount(d)
    local done, total = 0, 0
    for _, o in ipairs(d.objectives or {}) do
        total = total + 1
        if o.finished then
            done = done + 1
        end
    end
    if d.complete then
        if total == 0 then
            return 1, 1
        end
        return total, total
    end
    if total == 0 then
        return 0, 1
    end
    return done, total
end

function NAV.TL.showQuestText(row)
    if type(row) ~= "table" then
        return
    end
    local T = NAV.TL
    T.readingText = true
    local ok, err = pcall(function()
        local f = T.ensureReader()
        local d = T.readerData(row)
        T.lastText = { qid = d.qid, src = d.srcKey, data = d }
        f.head:SetText(d.title .. (d.elite and "  |cffff8000+|r" or ""))
        T.setLevel(f.lvl, d.level)
        local meta = {}
        if d.zone then
            meta[#meta + 1] = d.zone
        end
        -- 0.2.7.11: middle dot between giver and turn-in NPC (the arrow
        -- glyph is not in the WoW font). Same NPC for both: the name once.
        local giver, turn = d.giver, d.turnName
        if giver and turn and strtrim(giver):lower() == strtrim(turn):lower() then
            meta[#meta + 1] = giver
        elseif giver and turn then
            meta[#meta + 1] = giver .. " " .. T.DOT .. " " .. turn
        elseif giver then
            meta[#meta + 1] = giver
        elseif turn then
            meta[#meta + 1] = turn
        end
        if d.xp and d.xp > 0 then
            meta[#meta + 1] = NAV.comma(math.floor(d.xp)) .. " XP"
        end
        f.metaFull = table.concat(meta, "  " .. T.DOT .. "  ")
        f.meta:SetText(f.metaFull)
        -- at-a-glance line
        local glance = T.rdGlanceText(d)
        -- 0.2.7.32: drop the summary when it repeats an objective's text.
        if glance and T.rdSummaryRepeats(d, glance) then
            glance = nil
        end
        if f.glance then
            f.glance:SetText(glance or "")
            f.glance:SetShown(glance ~= nil and glance ~= "")
        end
        -- progress pill, only while the quest is in the log
        if f.pill then
            if d.inLog then
                local done, total = T.rdProgressCount(d)
                f.pill.text:SetText(done .. "/" .. total)
                if d.complete then
                    f.pill.text:SetTextColor(0.25, 1, 0.35)
                else
                    f.pill.text:SetTextColor(0.85, 0.9, 0.95)
                end
                f.pill:Show()
            else
                f.pill:Hide()
            end
        end
        f.src:SetText(d.src == "no source" and "" or d.src)
        if GameTooltip then
            GameTooltip:Hide()
        end
        f:Show()
        if f.Raise then
            f:Raise()
        end
        T.layoutReader(d)
    end)
    T.readingText = false
    if not ok then
        if log then log("quest text error: " .. tostring(err)) end
    end
end

-- 0.2.7.17: pinned ATTUNEMENTS header, 24 tall, same look as the Turn In zone
-- headers. Left: key glyph, ATTUNEMENTS (11 px caps, #87CCFF), "<dot> N steps".
-- Right: "next: <place>", dim 11 px. Open by default; the click state is saved.
function NAV.TL.paintAttuneHead(r, g)
    local T = NAV.TL
    local AT = QM.Attune
    T.bd(r, 0.08, 0.09, 0.11, 1, 0.22, 0.27, 0.32, 1)
    r.lvl:Hide()
    local startsOpen = not AT.closed()
    r.tlHeader, r.tlCurrent = AT.KEY, startsOpen
    local open = T.isOpen(AT.KEY, startsOpen)
    local c, s = T.CYAN, T.SUB_COL
    pcall(r.title.SetFont, r.title, "Fonts\\FRIZQT__.TTF", 11, "")
    pcall(r.info.SetFont, r.info, "Fonts\\FRIZQT__.TTF", 11, "")
    r.title:ClearAllPoints()
    r.title:SetPoint("LEFT", r, "LEFT", 6, 0)
    r.title:SetPoint("RIGHT", r.info, "LEFT", -4, 0)
    r.title:SetText((open and T.OPEN or T.SHUT) .. " " .. AT.KEY_ICON ..
        string.format(" |cff%02x%02x%02xATTUNEMENTS|r |cff%02x%02x%02x%s %s|r", c[1] * 255, c[2] * 255, c[3] * 255,
            s[1] * 255, s[2] * 255, s[3] * 255, T.DOT, AT.headCount(g)))
    r.info:SetTextColor(T.STEEL[1], T.STEEL[2], T.STEEL[3])
    r.info:SetJustifyH("RIGHT")
    r.info:SetText(g.next and ("next: " .. g.next) or "")
    T.fitRow(r, false)
    r.tlTip = (open and "Click to close." or "Click to open.") ..
        "\nAttunement and key quests in your log."
    return open
end

function NAV.TL.paintQuest(groups)
    local T = NAV.TL
    local c = T.lanes.quest.content
    local y, n, count = 0, 0, 0
    local seen = {}
    local suggest = T.questSuggest or NAV.suggest
    local zones = {}
    local openKey, firstKey
    local logRows = readLiveQuestLog()
    local byID = {}
    for _, row in ipairs(logRows or {}) do
        if row.questID then
            byID[row.questID] = row
        end
    end
    local dgQuest, dgQuestQids = nil, nil
    if QM.Dungeons and QM.Dungeons.collectForLane then
        local okQ, resQ = pcall(QM.Dungeons.collectForLane, "quest", { logRows = logRows })
        if okQ and resQ then
            dgQuest, dgQuestQids = resQ, resQ.qids
        end
    end
    -- Dungeon quests leave their zone group and go under their dungeon node.
    local dungeons, dungeonOrder = {}, {}
    for _, g in ipairs(groups) do
        local list = {}
        for _, row in ipairs(g.rows or {}) do
            local qid = row.questID
            if qid and not seen[qid] and not (dgQuestQids and dgQuestQids[qid]) and not questReadyForTurnIn(row) then
                seen[qid] = true
                -- Our compiled tables do not mark dungeon quests.
                local dArea, dName
                if dArea then
                    local dg = dungeons[dArea]
                    if not dg then
                        dg = { area = dArea, name = dName or "Dungeon", list = {} }
                        dungeons[dArea] = dg
                        dungeonOrder[#dungeonOrder + 1] = dg
                    end
                    dg.list[#dg.list + 1] = row
                else
                    list[#list + 1] = row
                end
            end
        end
        if #list > 0 then
            local label = g.zone
            if type(label) ~= "string" or strtrim(label) == "" then
                label = T.zoneOf(list[1])
            end
            local k = T.zoneHeadKey("quest:", g.key, label)
            zones[#zones + 1] = { key = k, label = label, current = g.current, list = list }
            if not firstKey then
                firstKey = k
            end
            if suggest and not openKey then
                for _, row in ipairs(list) do
                    if row.title == suggest then
                        openKey = k
                        break
                    end
                end
            end
        end
    end
    if not openKey then
        openKey = firstKey
    end
    -- 0.2.7.17: pinned ATTUNEMENTS group above the zone groups. Only attunement
    -- quests in the log; hidden entirely when there are none.
    local AT = QM.Attune
    local ag = nil
    if AT then
        local okA, res = pcall(AT.collect, readLiveQuestLog())
        ag = okA and res or nil
    end
    if ag then
        n = n + 1
        local h = T.row("quest", n)
        T.place(h, y, 24)
        local open = T.paintAttuneHead(h, ag)
        y = y - 26
        if open then
            for _, x in ipairs(ag.rows) do
                n = n + 1
                local r = T.row("quest", n)
                T.place(r, y - 1, T.QUEST_ROW_H)
                r.questRow = x.row
                T.setLevel(r.lvl, x.row.level)
                r.lvl:ClearAllPoints()
                r.lvl:SetPoint("LEFT", r, "LEFT", 2, 0)
                if r.qmCheck then
                    r.qmCheck:Hide()
                end
                local badge = (not x.optional) and (AT.KEY_ICON .. " ") or ""
                r.title:SetText(badge .. NAV.Mark(x.qid) .. tostring(x.row.title or ("Quest " .. x.qid)) .. (x.row.isElite and " |cffff8000+|r" or ""))
                local _, txt = T.progress(x.row)
                r.info:SetText(txt)
                T.fitRow(r, false)
                T.twoLineRow(r)
                if r.bar then
                    r.bar:Hide()
                end
                local m = T.MUTE
                r.info:SetText(AT.subLine(x, string.format("%02x%02x%02x", m[1] * 255, m[2] * 255, m[3] * 255)))
                r.tlTip = tostring(x.row.title) .. "\n" .. AT.chainName(x.e.chain) .. " attunement" ..
                    "\nClick: add to the trip and route to the next objective." ..
                    "\nRight-click: details · Shift-click: pick · Ctrl-Shift-click: hide"
                y = y - T.QUEST_ROW_PITCH
            end
        end
    end
    -- DUNGEONS group directly under ATTUNEMENTS (DungeonPanel.lua). Active incomplete dungeon quests only.
    local dgDrew = false
    if NAV.TL.paintDungeons and QM.Dungeons and dgQuest then
        local okD, ny, nn, drew, dCount = pcall(NAV.TL.paintDungeons, y, n, dgQuest, byID)
        if okD then
            y, n, dgDrew = ny, nn, drew
            count = count + (dCount or 0)
        elseif log then
            log("dungeons paint error: " .. tostring(ny))
        end
    end
    -- Dungeon nodes under the attunement group, one per dungeon, same header style as zones.
    table.sort(dungeonOrder, function(a, b)
        return tostring(a.name) < tostring(b.name)
    end)
    for _, dg in ipairs(dungeonOrder) do
        count = count + #dg.list
        n = n + 1
        local h = T.row("quest", n)
        T.place(h, y, 22)
        local open = T.paintOpenHead(h, "quest:dungeon:" .. tostring(dg.area), dg.name, false, #dg.list, true)
        y = y - 25
        if open then
            for _, row in ipairs(dg.list) do
                local qid = row.questID
                n = n + 1
                local r = T.row("quest", n)
                T.place(r, y - 1, T.QUEST_ROW_H)
                r.questRow = row
                T.setLevel(r.lvl, row.level)
                r.lvl:ClearAllPoints()
                r.lvl:SetPoint("LEFT", r, "LEFT", 2, 0)
                r.title:SetText(NAV.Mark(qid) .. tostring(row.title or ("Quest " .. qid)) .. (row.isElite and " |cffff8000+|r" or ""))
                local _, txt = T.progress(row)
                r.info:SetText(txt)
                r.info:SetTextColor(0.70, 0.82, 0.90)
                T.fitRow(r, false)
                T.twoLineRow(r)
                if r.bar then
                    r.bar:Hide()
                end
                local lines = {}
                for _, o in ipairs(row.objectives or {}) do
                    lines[#lines + 1] = (o.finished and "|cff1eff00" or "|cffffffff") .. tostring(o.text or "") .. "|r"
                end
                r.tlTip = tostring(row.title) .. "  (" .. tostring(dg.name) .. ")" .. (#lines > 0 and ("\n" .. table.concat(lines, "\n")) or "") ..
                    "\nClick: add to the trip and route to the next objective. Right-click: details · Shift-click: pick · Ctrl-Shift-click: hide"
                y = y - T.QUEST_ROW_PITCH
            end
        end
    end
    for _, z in ipairs(zones) do
        count = count + #z.list
        n = n + 1
        local h = T.row("quest", n)
        T.place(h, y, 22)
        local open = T.paintOpenHead(h, z.key, z.label, z.current, #z.list, z.key == openKey)
        if QM.ZoneClearUI then
            QM.ZoneClearUI.attach(h, z)
        end
        y = y - 25
        if open then
            for _, row in ipairs(z.list) do
                local qid = row.questID
                n = n + 1
                local r = T.row("quest", n)
                T.place(r, y - 1, T.QUEST_ROW_H)
                r.questRow = row
                T.setLevel(r.lvl, row.level)
                r.lvl:ClearAllPoints()
                r.lvl:SetPoint("LEFT", r, "LEFT", 2, 0)
                local starred = suggest and row.title == suggest
                r.title:SetText(NAV.Mark(qid) .. tostring(row.title or ("Quest " .. qid)) .. (row.isElite and " |cffff8000+|r" or ""))
                local _, txt = T.progress(row)
                r.info:SetText(txt)
                r.info:SetTextColor(0.70, 0.82, 0.90)
                T.fitRow(r, starred)
                T.twoLineRow(r)
                if r.bar then
                    r.bar:Hide()
                end
                local zname = T.zoneOf(row)
                local lines = {}
                for _, o in ipairs(row.objectives or {}) do
                    lines[#lines + 1] = (o.finished and "|cff1eff00" or "|cffffffff") .. tostring(o.text or "") .. "|r"
                end
                r.tlTip = tostring(row.title) .. "  (" .. zname .. ")" .. (#lines > 0 and ("\n" .. table.concat(lines, "\n")) or "") ..
                    "\nClick: add to the trip and route to the next objective. Right-click: details · Shift-click: pick · Ctrl-Shift-click: hide"
                if QM.QuestNotes and QM.QuestNotes.Has(qid) and QM.LS and QM.LS.makeEntry then
                    local qn = QM.LS.questNote(QM.LS.makeEntry(row, "quest", false, NAV.playerPos and NAV.playerPos() or nil))
                    if qn then
                        r.tlTip = tostring(row.title) .. "  (" .. zname .. ")" .. (#lines > 0 and ("\n" .. table.concat(lines, "\n")) or "") ..
                            "\n\n" .. QM.QuestNotes.Full(qn) ..
                            "\n\nClick: add to the trip and route to the next objective. Right-click: details · Shift-click: pick · Ctrl-Shift-click: hide"
                    end
                end
                y = y - T.QUEST_ROW_PITCH
            end
        end
    end
    if count == 0 and not dgDrew then
        n = n + 1
        local r = T.row("quest", n)
        T.place(r, y, 30)
        r.lvl:Hide()
        r.title:ClearAllPoints()
        r.title:SetPoint("LEFT", r, "LEFT", 6, 0)
        r.title:SetPoint("RIGHT", r, "RIGHT", -4, 0)
        r.title:SetText("|cffaaaaaaNothing in progress.|r")
        r.info:SetText("")
        y = y - 32
    end
    T.hideFrom("quest", n)
    c:SetHeight(math.max(10, -y + 4))
    T.syncThumb(T.lanes.quest)
    return count
end
-- 0.2.7.16: Turn In zone header, 24 tall. Left: zone in caps (11 px, #87CCFF) and
-- "\194\183 N turn-ins"; right: the travel note, dim 11 px. A group away from the
-- player's zone with more than three rows starts closed; a click opens it.
function NAV.TL.paintTurnHead(r, k, g)
    local T = NAV.TL
    T.bd(r, 0.08, 0.09, 0.11, 1, 0.22, 0.27, 0.32, 1)
    r.lvl:Hide()
    local startsOpen = not g.closed
    r.tlHeader, r.tlCurrent = k, startsOpen
    local open = T.isOpen(k, startsOpen)
    local zone, count = QM.TurnGroups.headText(g)
    local c, s = T.CYAN, T.SUB_COL
    pcall(r.title.SetFont, r.title, "Fonts\\FRIZQT__.TTF", 11, "")
    pcall(r.info.SetFont, r.info, "Fonts\\FRIZQT__.TTF", 11, "")
    r.title:ClearAllPoints()
    r.title:SetPoint("LEFT", r, "LEFT", 6, 0)
    r.title:SetPoint("RIGHT", r.info, "LEFT", -4, 0)
    r.title:SetText((open and T.OPEN or T.SHUT) ..
        string.format(" |cff%02x%02x%02x%s|r |cff%02x%02x%02x%s %s|r", c[1] * 255, c[2] * 255, c[3] * 255, zone,
            s[1] * 255, s[2] * 255, s[3] * 255, T.DOT, count))
    r.info:SetTextColor(T.STEEL[1], T.STEEL[2], T.STEEL[3])
    r.info:SetJustifyH("RIGHT")
    r.info:SetText(tostring(g.note or "route unknown"))
    T.fitRow(r, false)
    r.tlTip = (open and "Click to close this zone." or "Click to open this zone.") ..
        "\nGrouped by where each quest is turned in."
    return open
end

function NAV.TL.paintTurn(allRows)
    local T = NAV.TL
    local lane = T.lanes.turn
    local c = lane.content
    local st = NAV.stripState or {}
    local byID = {}
    for _, row in ipairs(allRows) do
        byID[row.questID] = row
    end
    local list = {}
    for _, it in ipairs(st.items or {}) do
        list[#list + 1] = { it = it, known = true }
    end
    for _, it in ipairs(st.unknown or {}) do
        list[#list + 1] = { it = it, known = false }
    end
    if not st.items then
        for _, row in ipairs(allRows) do
            if questReadyForTurnIn(row) then
                list[#list + 1] = { it = { qid = row.questID, title = row.title }, known = false }
            end
        end
    end
    table.sort(list, function(a, b)
        local ia = (st.inBest and st.inBest[a.it.qid]) and 1 or 0
        local ib = (st.inBest and st.inBest[b.it.qid]) and 1 or 0
        if ia ~= ib then
            return ia > ib
        end
        if a.known ~= b.known then
            return a.known
        end
        if (a.it.xp or 0) ~= (b.it.xp or 0) then
            return (a.it.xp or 0) > (b.it.xp or 0)
        end
        return a.it.qid < b.it.qid
    end)
    local candKeys = currentZoneCandidates()
    local isHere = {}
    for _, k in ipairs(candKeys or {}) do
        isHere[k] = true
    end
    for _, e in ipairs(list) do
        e.row = byID[e.it.qid] or { questID = e.it.qid, title = e.it.title }
    end
    -- Partition ready-to-turn-in dungeon quests into the #47D18C DUNGEONS group (zero duplicates).
    local dgTurn, dgTurnQids = nil, nil
    if T.paintDungeonsTurn and QM.Dungeons and QM.Dungeons.collectForLane then
        local okT, resT = pcall(QM.Dungeons.collectForLane, "turn", { logRows = allRows })
        if okT and resT then
            dgTurn, dgTurnQids = resT, resT.qids
        end
    end
    local outdoorList, dgList = {}, {}
    for _, e in ipairs(list) do
        if dgTurnQids and dgTurnQids[e.it.qid] then
            dgList[#dgList + 1] = e
        else
            outdoorList[#outdoorList + 1] = e
        end
    end
    -- 0.2.7.16: grouped by the zone where each quest is turned in (QM.TurnGroups).
    local here = NAV.playerPos and NAV.playerPos() or nil
    local order = QM.TurnGroups.build(outdoorList, here, isHere)
    local dgEntryByQid = {}
    if #dgList > 0 then
        QM.TurnGroups.build(dgList, here, isHere)
        for _, e in ipairs(dgList) do
            dgEntryByQid[e.it.qid] = e
        end
    end
    local suggest = T.questSuggest or NAV.suggest
    local starQid
    if #list > 0 then
        starQid = list[1].it.qid
    end
    if suggest then
        for _, e in ipairs(list) do
            local title = e.it.title or (e.row and e.row.title)
            if title == suggest then
                starQid = e.it.qid
                break
            end
        end
    end
    local y, n, best = 0, 0, 0
    for _, g in ipairs(order) do
        local k = T.zoneHeadKey("turn:", g.key, g.name)
        n = n + 1
        local h = T.row("turn", n)
        T.place(h, y, 24)
        local open = T.paintTurnHead(h, k, g)
        y = y - 26
        for _, e in ipairs(g.rows) do
            local it = e.it
            if e.known then
                best = best + (it.xp or 0)
            end
            if open then
                n = n + 1
                local r = T.row("turn", n)
                T.place(r, y - 1, T.QUEST_ROW_H)
                r.questRow = e.row
                T.setLevel(r.lvl, r.questRow.level)
                r.lvl:ClearAllPoints()
                r.title:SetText(NAV.Mark(it.qid) .. tostring(it.title or ("Quest " .. it.qid)))
                local starred = (it.qid == starQid)
                local sub = QM.TurnGroups.subLine(e)
                if e.known then
                    r.info:SetText(sub)
                    local ck = NAV.checkFor(r, c)
                    ck.qmQid = it.qid
                    pcall(ck.SetFrameLevel, ck, (r:GetFrameLevel() or 1) + 3)
                    ck:ClearAllPoints()
                    ck:SetPoint("LEFT", r, "LEFT", 0, 0)
                    NAV.paintCheck(ck, it.qid)
                    ck:Show()
                    r.lvl:SetPoint("LEFT", ck, "RIGHT", 2, 0)
                    T.fitRow(r, starred)
                    T.twoLineRow(r)
                    r.tlTip = tostring(it.title) .. "  (" .. e.zname .. ")\n+" .. NAV.comma(it.xp) .. " XP (" .. tostring(it.source) .. ")" ..
                        "\nBox: counts toward the level figures below. Click the name: add the turn-in to the trip." ..
                        "\nRight-click: details · Shift-click: pick · Ctrl-Shift-click: hide"
                else
                    r.info:SetText(sub)
                    r.lvl:SetPoint("LEFT", r, "LEFT", 2, 0)
                    T.fitRow(r, starred)
                    T.twoLineRow(r)
                    r.tlTip = tostring(it.title) .. "  (" .. e.zname .. ")\nXP unknown, not counted. Click: add the turn-in to the trip." ..
                        "\nRight-click: details · Shift-click: pick · Ctrl-Shift-click: hide"
                end
                if e.guessed then
                    -- the guess ends the second line, dim
                    local m = T.MUTE
                    r.info:SetText(sub .. (sub ~= "" and " " .. T.DOT .. " " or "") ..
                        string.format("|cff%02x%02x%02xzone guessed|r", m[1] * 255, m[2] * 255, m[3] * 255))
                end
                y = y - T.QUEST_ROW_PITCH
            end
        end
    end
    if dgTurn and T.paintDungeonsTurn then
        local okD, ny, nn, drew, dgBest = pcall(T.paintDungeonsTurn, y, n, dgTurn, dgEntryByQid, starQid)
        if okD and drew then
            y, n = ny, nn
            best = best + (dgBest or 0)
        elseif not okD and log then
            log("dungeons turn paint error: " .. tostring(ny))
        end
    end
    if n == 0 then
        n = n + 1
        local r = T.row("turn", n)
        T.place(r, y, 30)
        r.lvl:Hide()
        r.title:ClearAllPoints()
        r.title:SetPoint("LEFT", r, "LEFT", 6, 0)
        r.title:SetPoint("RIGHT", r, "RIGHT", -4, 0)
        r.title:SetText("|cffaaaaaaNothing ready to turn in.|r")
        r.info:SetText("")
        y = y - 32
    end
    T.hideFrom("turn", n)
    c:SetHeight(math.max(10, -y + 4))
    T.syncThumb(T.lanes.turn)
    T.paintFigures()
    return #list, best
end

function NAV.TL.paintInner()
    local T = NAV.TL
    local f = T.frame
    -- 0.6.3: the zone tree lists every zone that has picks (the old list keeps its
    -- cap of 4 other zones, which hid Stonetalon Mountains).
    ZF.otherZonesOverride = 99
    local prep = { pcall(prepareQuestLogGroups) }
    ZF.otherZonesOverride = nil
    if not prep[1] then
        error(prep[2], 0)
    end
    local groups, label, shown, hidden, showElites, pickByID, allCount, feedAdded, feedHidden, feedResult = unpack(prep, 2, 12)
    local allRows = readLiveQuestLog()
    local here = NAV.playerPos()
    NAV.StripCompute(allRows, here)
    NAV.Suggest(here)
    T.questSuggest = T.nearestQuestTitle(groups, here)
    T.paintTabs()
    T.paintSaved()
    T.paintRescan()
    if QM.GuideMe and QM.GuideMe.paintButtons then
        QM.GuideMe.paintButtons(f)
    end
    local hiddenN = (hidden or 0) + (feedHidden or 0)
    f.pill.text:SetText(string.format("Show Elite Quests (%s %s %d hidden)", showElites and "on" or "off", T.DOT, hiddenN))
    if showElites then
        T.bd(f.pill, 0.10, 0.30, 0.12, 1, 0.3, 0.9, 0.35, 1)
        T.bd(f.pill.sw, 0.20, 0.70, 0.28, 1, 0.35, 0.95, 0.40, 1)
        T.bd(f.pill.knob, 0.95, 1, 0.95, 1, 0, 0, 0, 0)
        f.pill.knob:ClearAllPoints()
        f.pill.knob:SetPoint("RIGHT", f.pill.sw, "RIGHT", -1, 0)
        f.pill.knob.on = true
    else
        T.bd(f.pill, 0.12, 0.12, 0.13, 1, 0.45, 0.45, 0.45, 1)
        T.bd(f.pill.sw, 0.25, 0.25, 0.25, 1, 0.4, 0.4, 0.4, 1)
        T.bd(f.pill.knob, 0.85, 0.85, 0.85, 1, 0, 0, 0, 0)
        f.pill.knob:ClearAllPoints()
        f.pill.knob:SetPoint("LEFT", f.pill.sw, "LEFT", 1, 0)
        f.pill.knob.on = false
    end
    local picks = T.paintPick(groups, label, allRows, showElites)
    local inProgress = T.paintQuest(groups)
    local ready, best = T.paintTurn(allRows)
    if T.dgFinish then
        T.dgFinish()
    end
    local parts = {
        string.format("|cff1eff00%d ready to turn in|r", ready),
        string.format("%d to pick up", picks),
        string.format("%d in log", allCount or #allRows),
    }
    if best and best > 0 then
        parts[#parts + 1] = "turn-in total |cff1eff00+" .. NAV.comma(best) .. " XP|r"
    end
    local tail = ""
    if feedResult and feedResult.status ~= "ok" and feedResult.message then
        tail = "   |cffaaaaaa(" .. ZF.truncate(tostring(feedResult.message), 70) .. ")|r"
    end
    f.summary:SetText(table.concat(parts, " " .. T.DOT .. " ") .. tail)
    T.lastCounts = { ready = ready, picks = picks, inLog = allCount or #allRows, questing = inProgress, best = best }
    T.markSelected(T.selQid)
end

function NAV.TL.paint()
    local T = NAV.TL
    if T.readingText then
        return
    end
    if not (T.frame and T.frame:IsShown()) then
        return
    end
    local ok, err = pcall(T.paintInner)
    if ok then
        T.lastError = nil
        T.paintSaved()
    else
        log("Three Lanes paint error: " .. tostring(err))
        T.lastError = tostring(err)
        T.paintSaved()
        if T.frame.summary then
            T.frame.summary:SetText("|cffff6060Questmeister hit an error drawing this panel: " .. ZF.truncate(tostring(err), 110) .. "|r")
        end
    end
end

-- True when Questmeister is guiding a picked route (bar has the next step).
function NAV.TL.routeOn()
    return (NAV.G and NAV.G.Active and NAV.G.Active()) or (NAV.PK and NAV.PK.chosen) and true or false
end

-- Size the footer: two-line help when idle, or a short clear pad while a route is on.
function NAV.TL.applyFoot()
    local T = NAV.TL
    local f = T.frame
    if not f then
        return
    end
    local on = T.routeOn()
    if on then
        T.FOOT, T.H = T.FOOT_ROUTE, T.H_ROUTE
        if f.hint then
            f.hint:Hide()
        end
    else
        T.FOOT, T.H = T.FOOT_HELP, T.H_OPEN
        if f.hint then
            f.hint:Show()
        end
    end
    f:SetHeight(T.H)
    if T.lanes then
        local n = 0
        for _, key in ipairs({ "pick", "quest", "turn" }) do
            n = n + 1
            local p = T.lanes[key]
            if p then
                local x = 14 + (n - 1) * (T.COLW + T.GAP)
                p:ClearAllPoints()
                p:SetPoint("TOPLEFT", f, "TOPLEFT", x, T.TOP)
                p:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", x, T.FOOT)
            end
        end
    end
end

function NAV.TL.toggle(show)
    -- Do not build the list at login just to hide it.
    if show == false and not NAV.TL.frame then
        if QM.db then
            local s = QM.db().settings
            if s then
                s.mainShown = false
            end
        end
        if NAV.Bar and NAV.Bar.syncToggle then
            NAV.Bar.syncToggle()
        end
        return
    end
    local f = NAV.TL.ensure()
    if show == true then
        f:Show()
    elseif show == false then
        f:Hide()
    elseif f:IsShown() then
        f:Hide()
    else
        f:Show()
    end
    local open = f:IsShown() and true or false
    if QM.db then
        local s = QM.db().settings
        if s then
            s.mainShown = open
        end
    end
    if open then
        NAV.TL.applyFoot()
        NAV.TL.paint()
    end
    if NAV.Bar and NAV.Bar.syncToggle then
        NAV.Bar.syncToggle()
    end
    if NAV.Bar and NAV.Bar.anchor then
        NAV.Bar.anchor()
    end
end

-- Park Three Lanes to the left of rel (Lodestar uses the wrap, gap 12 px).
function NAV.TL.placeNextTo(rel)
    local f = NAV.TL.ensure()
    if not (f and rel) then
        return f
    end
    if f._stayPut then
        return f
    end
    f:ClearAllPoints()
    f:SetPoint("TOPRIGHT", rel, "TOPLEFT", -12, 0)
    return f
end

-- Lanes:Select(questId). Mark the quest, show the pane, and start
-- the route through the existing picker / click path. No new router here.
function NAV.TL.Select(qid, row, lane)
    qid = asNumber(qid)
    if not qid then
        return false
    end
    if type(row) ~= "table" then
        row = QM.liveQuestRow and QM.liveQuestRow(qid) or { questID = qid }
    end
    if not lane then
        if row.available then
            lane = "pick"
        elseif row.turnin or (questReadyForTurnIn and questReadyForTurnIn(row)) then
            lane = "turn"
        else
            lane = "quest"
        end
    end
    local f = NAV.TL.ensure()
    -- Honor the hidden state: a Lodestar click or route change must not force the list open.
    if f:IsShown() then
        f:Show()
        NAV.TL.applyFoot()
    end
    -- Existing route start only. Lodestar must not own routing. In picker mode the
    -- highlight follows the selection (PK.setSelection), which moves only when a
    -- route starts; a quest with no location leaves the selection where it was.
    local picker = NAV.on("pickerMode") and NAV.PK and NAV.PK.Open
    if not picker then
        NAV.TL.markSelected(qid)
    end
    if picker then
        NAV.PK.Open(row, lane)
    elseif QM.clickQuestLogButton then
        QM.clickQuestLogButton({ questRow = row, laneKey = lane }, "LeftButton")
    end
    if NAV.TL.paint then
        pcall(NAV.TL.paint)
    end
    return true
end

