-- Questmeister Lanes.lua (0.2.4 neon chrome; moved from GrokbotConnect.lua 0.6.10 lines 9460-11343).
local _, QM = ...
local NAV, QUESTLOG_UNKNOWN_ZONE, QuestieFeedAdapter, ZF, asNumber, clickQuestLogButton = QM.NAV, QM.QUESTLOG_UNKNOWN_ZONE, QM.QuestieFeedAdapter, QM.ZF, QM.asNumber, QM.clickQuestLogButton
local currentZoneCandidates, eliteQuestsShown, log, pcallVal, playerLevelNow, prepareQuestLogGroups = QM.currentZoneCandidates, QM.eliteQuestsShown, QM.log, QM.pcallVal, QM.playerLevelNow, QM.prepareQuestLogGroups
local public, questReadyForTurnIn, questZoneKey, readLiveQuestLog, setEliteQuestsShown, telemetryLastCapturedAt = QM.public, QM.questReadyForTurnIn, QM.questZoneKey, QM.readLiveQuestLog, QM.setEliteQuestsShown, QM.telemetryLastCapturedAt

-- Three Lanes (0.6.0, Robin's rev 11 mockup, go-ahead Dec 3 2026 1:16 PM CST).
-- Replaces the single quest list as the main panel: Pick Up (Zone Feed pickups in a
-- zone tree), Questing (log quests with objective bars) and Turn In (ready quests,
-- level strip checks, Best set). Same data as 0.5.0: prepareQuestLogGroups, the
-- Zone Feed, the Questie adapter (read-only) and NAV. No new main-chunk locals.
NAV.TL = {
    W = 860, H = 570, COLW = 270, GAP = 11, TOP = -118, FOOT = 54,
    HINT_H = 36, HINT_Y = 12,   -- two 10 px lines, 12 px above the frame edge (6+ px above the rim)
    FOOT_HELP = 54, H_OPEN = 570,   -- help text visible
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
    CHECK = "|TInterface\\Buttons\\UI-CheckBox-Check:16:16:0:0:32:32:0:32:0:32:255:40:40|t",
    UP = "|TInterface\\Buttons\\Arrow-Up-Up:12:12:0:-2|t",
    DOWN = "|TInterface\\Buttons\\Arrow-Down-Up:12:12:0:2|t",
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

-- Minutes since the last snapshot in memory (the file itself is written on /reload).
function NAV.TL.paintSaved()
    local T = NAV.TL
    local f = T.frame
    if not f then
        return
    end
    local at = asNumber(telemetryLastCapturedAt()) -- Questmeister, read-only, optional
    if not at then
        f.saved:SetText("|cffaaaaaaNo data saved yet|r")
        f.dot:SetColorTexture(0.5, 0.5, 0.5, 1)
        return
    end
    local m = math.floor(math.max(0, time() - at) / 60)
    local txt
    if m < 1 then
        txt = "Data saved just now"
    elseif m == 1 then
        txt = "Data saved 1 min ago"
    else
        txt = "Data saved " .. tostring(m) .. " min ago"
    end
    f.saved:SetText(txt)
    if m <= 15 then
        f.dot:SetColorTexture(0.12, 0.85, 0.25, 1)
    else
        f.dot:SetColorTexture(0.53, 0.80, 1.0, 1)
    end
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
            -- 0.2.6.1: right-click on a quest row opens the Suppress menu. A ready
            -- turn-in has no Suppress; it keeps the old right-click.
            local lk = self.laneKey
            if (lk == "pick" or lk == "quest") and QM.OpenSuppressMenu and QM.OpenSuppressMenu(self.questRow) then
                return
            end
        end
        if self.tlHeader then
            local k = self.tlHeader
            NAV.TL.open[k] = not NAV.TL.isOpen(k, self.tlCurrent)
            NAV.TL.paint()
            return
        end
        if self.questRow then
            -- 0.2.7.4 (FR-2): shift + left click on any quest row, Pick Up included, shows the
            -- quest's full text. A plain click keeps its route behaviour.
            if NAV.TL.shiftText(mouseButton, self.questRow) then
                return
            end
            clickQuestLogButton(self, mouseButton)
            if self.questRow and self.questRow.questID then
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
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT", r:GetParent(), "TOPLEFT", 0, y)
    r:SetPoint("TOPRIGHT", r:GetParent(), "TOPRIGHT", 0, y)
    r:SetHeight(h)
    r.tlHeader, r.tlCurrent, r.questRow, r.tlTip = nil, nil, nil, nil
    pcall(r.SetBackdrop, r, nil)
    r.lvl:Show()
    r.title:ClearAllPoints()
    r.title:SetPoint("LEFT", r.lvl, "RIGHT", 5, 0)
    r.title:SetPoint("RIGHT", r.info, "LEFT", -4, 0)
    r.info:ClearAllPoints()
    r.info:SetPoint("RIGHT", r, "RIGHT", -2, 0)
    r.info:SetTextColor(0.62, 0.62, 0.62)
    r.title:SetTextColor(1, 1, 1)
    if r.bar then
        r.bar:Hide()
    end
    if r.gbcCheck then
        r.gbcCheck:Hide()
        r.gbcCheck.gbcQid = nil
    end
    if r.star then
        r.star:Hide()
        r.star.shownStar = nil
    end
    if r.zoneFs then
        r.zoneFs:Hide()
        r.zoneFs:SetText("")
    end
    if r.wash then
        r.wash:Hide()
    end
    if r.inset then
        r.inset:Hide()
    end
    r:Show()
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
    local ck = r.gbcCheck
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
        if pool[i].gbcCheck then
            pool[i].gbcCheck:Hide()
            pool[i].gbcCheck.gbcQid = nil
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
    local A = QuestieFeedAdapter
    local st = A.Status()
    if st ~= "ok" then
        return nil, "Questie is not ready, so class pickups can't be listed yet."
    end
    if not ZF.zoneFeedEnsureCatalog() or not c.catalog then
        return nil, "Reading Questie's quest list. Class pickups fill in within a few seconds."
    end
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
    local key = table.concat({ level, completedCount, table.concat(sig, ","), tostring(showElites) }, "|")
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
    local ctx = {
        level = level, gray = ZF.zoneFeedGrayLevel(level), inLog = inLog, completed = completed,
        haveCompletedList = haveList, zoneArea = A.ZoneArea(A.AreaForUiMap(uiMap)), uiMap = uiMap,
        px = px, py = py, goal = goal, goalFaction = goalFaction, spfBudget = 4,
    }
    local list = {}
    for _, entry in ipairs(c.catalog) do
        if (entry.sort or 0) < 0 and (entry.req or 0) <= level then
            local cls = asNumber(A.Field(entry.id, "requiredClasses"))
            if cls and cls > 0 then
                local e2 = { id = entry.id, req = entry.req, lvl = entry.lvl, max = entry.max, sort = 0, zone = entry.zone }
                local okE, eligible = pcall(ZF.zoneFeedEligible, e2, ctx)
                if okE and eligible then
                    local okS, rec = pcall(ZF.zoneFeedScore, e2, ctx)
                    if okS and type(rec) == "table" and (showElites or not rec.isElite) and not (SUP and SUP.is(rec.questID)) then
                        list[#list + 1] = rec
                    end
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
    local cls = asNumber(QuestieFeedAdapter.Field(qid, "requiredClasses"))
    return cls and cls > 0 or false
end


function NAV.TL.rowIsSelected(r)
    if not r or not r.questRow then
        return false
    end
    local qid = r.questRow.questID
    return qid and NAV.TL.selQid == qid
end

function NAV.TL.showRowChrome(r, mode)
    if not (r and r.wash) then
        return
    end
    local selected = NAV.TL.rowIsSelected(r)
    if selected or mode == "selected" then
        r.wash:Show()
        if r.inset then
            r.inset:Show()
        end
    elseif mode == "hover" then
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
    f.tabClass.text:SetText("Class: " .. T.className())
    for _, b in ipairs({ f.tabZones, f.tabClass }) do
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
    -- 0.2.6.5: the title opens the About frame. A transparent button sits over the title
    -- text. Hover brightens the title and shows a tooltip. It takes the same session drag
    -- as the header band, so the panel still moves when grabbed by its title; a click that
    -- is not a drag opens About. Rescan sits beside it and is not covered.
    local titleBtn = CreateFrame("Button", "QuestmeisterTitleButton", f)
    titleBtn:SetPoint("TOPLEFT", title, "TOPLEFT", -2, 2)
    titleBtn:SetPoint("BOTTOMRIGHT", title, "BOTTOMRIGHT", 2, -2)
    titleBtn:RegisterForClicks("LeftButtonUp")
    titleBtn:SetScript("OnClick", function()
        if QM.About and QM.About.toggle then
            QM.About.toggle()
        end
    end)
    titleBtn:SetScript("OnEnter", function()
        title:SetTextColor(T.CYAN[1], T.CYAN[2], T.CYAN[3])
        if GameTooltip then
            GameTooltip:SetOwner(titleBtn, "ANCHOR_BOTTOM")
            GameTooltip:SetText("About Questmeister", 1, 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    titleBtn:SetScript("OnLeave", function()
        title:SetTextColor(0.84, 0.90, 0.96)
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    if QM.allowSessionDrag then
        QM.allowSessionDrag(titleBtn, f)
    end
    f.titleButton = titleBtn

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
    f.tabClass = tabButton("class", "Class", 120)
    f.tabClass:SetPoint("LEFT", f.tabZones, "RIGHT", 6, 0)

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
        for _, w in ipairs({ close, f.rescan, f.titleButton, f.tabZones, f.tabClass, f.keyBox, f.pill }) do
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
        { 0.04, 0.12, 0.08 }, { T.GREEN[1], T.GREEN[2], T.GREEN[3] }, 206)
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
    hint:SetText("Pick Up, Questing and Turn In: click a zone header to open or close it. Pick Up opens your current zone first. Questing and Turn In open the zone of the top (starred) quest first; other zones stay collapsed with a count. Click any quest to route there. Shift-click a Questing or Turn In quest to read its text.")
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
function NAV.TL.buildFigures(p)
    local T = NAV.TL
    local g = CreateFrame("Frame", nil, p)
    g:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 8, 6)
    g:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -8, 6)
    g:SetHeight(196)
    local sep = g:CreateTexture(nil, "ARTWORK")
    sep:SetHeight(1)
    sep:SetPoint("TOPLEFT", g, "TOPLEFT", 0, -2)
    sep:SetPoint("TOPRIGHT", g, "TOPRIGHT", 0, -2)
    sep:SetColorTexture(0.20, 0.62, 0.28, 0.8)
    g.nextL = T.fs(g, "GameFontHighlightSmall", 11, 0.85, 0.85, 0.85)
    g.nextL:SetPoint("TOPLEFT", g, "TOPLEFT", 0, -10)
    g.curL = T.fs(g, "GameFontHighlightSmall", 11, 0.85, 0.85, 0.85)
    g.curL:SetJustifyH("RIGHT")
    g.curL:SetPoint("TOPRIGHT", g, "TOPRIGHT", 0, -10)
    local bar = CreateFrame("StatusBar", nil, g)
    bar:SetPoint("TOPLEFT", g, "TOPLEFT", 0, -28)
    bar:SetPoint("TOPRIGHT", g, "TOPRIGHT", 0, -28)
    bar:SetHeight(10)
    bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    bar:SetStatusBarColor(0.58, 0.30, 0.85)
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(0)
    local bbg = bar:CreateTexture(nil, "BACKGROUND")
    bbg:SetAllPoints(bar)
    bbg:SetColorTexture(0.12, 0.08, 0.16, 1)
    g.bar = bar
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
    g.bestL:SetPoint("TOPLEFT", g, "TOPLEFT", 0, -94)
    g.bestL:SetPoint("TOPRIGHT", g, "TOPRIGHT", 0, -94)
    g.note = T.fs(g, "GameFontDisableSmall", 10, 0.65, 0.65, 0.65)
    if g.note.SetWordWrap then
        g.note:SetWordWrap(true)
    end
    g.note:SetPoint("TOPLEFT", g, "TOPLEFT", 0, -112)
    g.note:SetPoint("TOPRIGHT", g, "TOPRIGHT", 0, -112)
    g.note:SetHeight(40)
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
    g.best:SetPoint("BOTTOMLEFT", g, "BOTTOMLEFT", 0, 2)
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
        g.nextL:SetText(why)
        g.curL:SetText("")
        g.bar:SetValue(0)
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
    g.nextL:SetText("Next level |cffffffff" .. NAV.comma(st.xpMax) .. "|r")
    g.curL:SetText("Current XP |cffffffff" .. NAV.comma(st.xp) .. "|r")
    g.bar:SetMinMaxValues(0, math.max(1, st.xpMax))
    g.bar:SetValue(st.xp)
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
        g.ban.text:SetTextColor(T.STEEL[1], T.STEEL[2], T.STEEL[3])
        g.ban.text:SetText(T.DOWN .. " " .. NAV.comma(target - sum) .. " XP short of the next level")
    end
    local nb = #(st.best or {})
    local bestText
    if #(st.items or {}) == 0 then
        bestText = "|cffaaaaaaNothing ready with known XP.|r"
    elseif total < target then
        bestText = string.format("%s Best set: all %d +%s (short %s)", T.CHECK, #st.items, NAV.comma(total), NAV.comma(target - total))
    else
        bestText = string.format("%s Best set (%d quest%s) +%s", T.CHECK, nb, nb == 1 and "" or "s", NAV.comma(st.bestXP or 0))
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
        local bestM
        local ctx = { budget = 0 }
        for _, g in ipairs(groups or {}) do
            for _, row in ipairs(g.rows or {}) do
                if row.questID and not questReadyForTurnIn(row) then
                    local stop = NAV.objectiveStop(row, here)
                    if stop then
                        local m = NAV.minutes(here, stop, ctx)
                        if not bestM or m < bestM then
                            best, bestM = row.title, m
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
-- 0.2.1, Robin's Option A: Pick Up quests whose givers stand relatively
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
NAV.TL.BAND_PITCH = 21 -- a Pick Up row's slot: 20 px row plus 1 px (pickRow)
NAV.TL.BAND_GAP = 2

-- Giver spot of a Pick Up record as { map, x, y } (0-1 fractions), or nil.
function NAV.TL.giverPoint(rec)
    local g = rec and rec.giver
    if type(g) ~= "table" or not g.area then
        return nil
    end
    local A = QuestieFeedAdapter
    local map = type(A.UiMapForArea) == "function" and asNumber(pcallVal(A.UiMapForArea, g.area)) or nil
    local x, y = asNumber(g.x), asNumber(g.y)
    if not (map and x and y) then
        return nil
    end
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
    local function header(k, text, current, count)
        n = n + 1
        local r = T.row("pick", n)
        T.place(r, y, 22)
        local open = T.paintOpenHead(r, k, text, current, count)
        y = y - 25
        return open
    end
    local function pickRow(rec, starred, banded)
        n = n + 1
        local r = T.row("pick", n)
        T.place(r, y - 1, 20)
        r.questRow = rec
        -- 0.2.1: banded rows leave room for the area bar left of the level badge.
        r.lvl:ClearAllPoints()
        r.lvl:SetPoint("LEFT", r, "LEFT", banded and 8 or 2, 0)
        T.setLevel(r.lvl, rec.level)
        r.title:SetText(NAV.Mark(rec.questID) .. tostring(rec.title) .. (rec.isElite and " |cffff8000+|r" or ""))
        r.info:SetText(T.pickInfo(rec))
        T.fitRow(r, starred)
        local fh, fr = ZF.zoneFeedRowParts(rec, rec.rank, nil)
        r.tlTip = fh .. "\n" .. fr .. "\nClick: add to the trip and route to the giver. Right-click: menu (Suppress)."
        y = y - 21
    end
    if T.tab == "class" then
        local list, msg = T.classPicks(allRows, showElites)
        local k = "class:"
        if header(k, T.className() .. " quests", true, list and #list or 0) then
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
        for _, g in ipairs(groups) do
            local picks = {}
            for _, rec in ipairs(g.recs or {}) do
                if rec.available then
                    picks[#picks + 1] = rec
                end
            end
            total = total + #picks
            if #picks > 0 or g.current then
                local k = "zone:" .. tostring(g.key or g.zone)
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
    end
    T.hideFrom("pick", n)
    c:SetHeight(math.max(10, -y + 4))
    T.syncThumb(T.lanes.pick)
    return total
end

-- Zone labels and Shift-click quest text (0.6.5). Helpers live on NAV.TL.

-- Class, profession or holiday category name for a negative Questie zoneOrSort,
-- or nil when Questie does not give a name. Never invents a label.
function NAV.TL.sortLabel(sortId)
    sortId = asNumber(sortId)
    if not sortId or sortId >= 0 then
        return nil
    end
    local loader = rawget(_G, "QuestieLoader")
    if type(loader) == "table" and type(loader.ImportModule) == "function" then
        local names = { "GetSortName", "GetZoneOrSortName", "GetZoneName" }
        local mods = { "ZoneDB", "l10n", "QuestieDB" }
        for _, modName in ipairs(mods) do
            local ok, mod = pcall(loader.ImportModule, modName)
            if ok and type(mod) == "table" then
                for _, meth in ipairs(names) do
                    if type(mod[meth]) == "function" then
                        local a = public(pcallVal(mod[meth], mod, sortId))
                        if type(a) ~= "string" or a == "" then
                            a = public(pcallVal(mod[meth], sortId))
                        end
                        if type(a) == "string" and strtrim(a) ~= "" then
                            return strtrim(a)
                        end
                    end
                end
                local lookup = mod.questCategoryLookup or mod.sortNames or mod.SortNames
                if type(lookup) == "table" then
                    local a = public(lookup[sortId])
                    if type(a) == "string" and strtrim(a) ~= "" then
                        return strtrim(a)
                    end
                end
            end
        end
    end
    return nil
end

-- Zone shown on a Questing or Turn In row. Prefers the quest log header the
-- quest sits under. If that is missing, uses Questie's zoneOrSort (zone name
-- when positive; class, profession or holiday category when a name can be
-- read). "Unknown zone" when no name is available. Never invents a name.
function NAV.TL.zoneOf(row)
    local name = type(row) == "table" and public(row.zone) or nil
    if type(name) == "string" then
        name = strtrim(name)
        if name ~= "" then
            return name
        end
    end
    local qid = type(row) == "table" and asNumber(row.questID) or nil
    if qid then
        local zos = asNumber(QuestieFeedAdapter.Field(qid, "zoneOrSort"))
        if zos and zos > 0 then
            local area = QuestieFeedAdapter.ZoneArea(zos)
            local zname = ZF.zoneFeedAreaName(area)
            if type(zname) == "string" and strtrim(zname) ~= "" then
                return strtrim(zname)
            end
        elseif zos and zos < 0 then
            local cat = NAV.TL.sortLabel(zos)
            if type(cat) == "string" and strtrim(cat) ~= "" then
                return strtrim(cat)
            end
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
                if NAV.TL.shiftText(mouseButton, self.pickRec) then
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
    local desc = NAV.TL.flattenText(QuestieFeedAdapter.Field(qid, "description"))
    local objPara = NAV.TL.flattenText(QuestieFeedAdapter.Field(qid, "objectivesText"))
        or NAV.TL.flattenText(QuestieFeedAdapter.Field(qid, "objectiveText"))
    local src = nil
    if desc or objPara then
        src = "Questie"
    end
    if not desc then
        local fb = rawget(_G, "ForeverDB")
        if type(fb) == "table" then
            local q = fb.quests or fb.Quests or fb.QuestDB
            if type(q) == "table" and type(q[qid]) == "table" then
                local rec = q[qid]
                desc = NAV.TL.flattenText(rec.description or rec.text or rec.questText)
                if not objPara then
                    objPara = NAV.TL.flattenText(rec.objectivesText or rec.objectiveText)
                end
                if desc or objPara then
                    src = "ForeverDB"
                end
            end
        end
    end
    return desc, objPara, src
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
        title = NAV.TL.flattenText(QuestieFeedAdapter.Field(qid, "name")) or ""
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
    -- 2. Questie, then ForeverDB (NAV.TL.altQuestText).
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

function NAV.TL.ensureReader()
    local T = NAV.TL
    if T.reader then
        return T.reader
    end
    local f = CreateFrame("Frame", "QuestmeisterQuestTextFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    if QM.scaleFrame then
        QM.scaleFrame(f)
    end
    f:SetWidth(460)
    f:SetHeight(400)
    f:SetPoint("CENTER", UIParent, "CENTER", 200, 20)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self)
        self:StartMoving()
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
    end)
    if QM.ApplyNeonChrome then
        QM.ApplyNeonChrome(f, { fill = "solid", state = "idle" })
    else
        T.bd(f, 0.035, 0.035, 0.04, 0.97, T.CYAN[1], T.CYAN[2], T.CYAN[3], 1, 2)
    end
    if type(UISpecialFrames) == "table" then
        tinsert(UISpecialFrames, "QuestmeisterQuestTextFrame")
    end
    local head = T.fs(f, "GameFontNormalLarge", 16, 0.84, 0.90, 0.96)
    head:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -12)
    head:SetPoint("RIGHT", f, "RIGHT", -40, 0)
    f.head = head
    local sub = T.fs(f, "GameFontHighlightSmall", 10, 0.62, 0.62, 0.62)
    sub:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -2)
    sub:SetPoint("RIGHT", f, "RIGHT", -40, 0)
    f.sub = sub
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, -2)
    close:SetScript("OnClick", function()
        f:Hide()
    end)
    local sf = CreateFrame("ScrollFrame", "QuestmeisterQuestTextScroll", f)
    sf:EnableMouse(true)
    sf:EnableMouseWheel(true)
    sf:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -48)
    sf:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -28, 16)
    local c = CreateFrame("Frame", nil, sf)
    c:SetWidth(416)
    c:SetHeight(10)
    sf:SetScrollChild(c)
    local body = c:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    pcall(body.SetFont, body, "Fonts\\FRIZQT__.TTF", 12, "")
    body:SetJustifyH("LEFT")
    body:SetJustifyV("TOP")
    body:SetWidth(416)
    body:SetPoint("TOPLEFT", c, "TOPLEFT", 0, 0)
    body:SetTextColor(0.9, 0.9, 0.9)
    if body.SetWordWrap then
        body:SetWordWrap(true)
    end
    f.scroll, f.bodyChild, f.body = sf, c, body
    local function wheel(_, delta)
        local cur = sf:GetVerticalScroll() or 0
        local maxs = 0
        if sf.GetVerticalScrollRange then
            maxs = sf:GetVerticalScrollRange() or 0
        else
            maxs = math.max(0, (c:GetHeight() or 0) - (sf:GetHeight() or 0))
        end
        sf:SetVerticalScroll(math.min(maxs, math.max(0, cur - (delta or 0) * 36)))
    end
    sf:SetScript("OnMouseWheel", wheel)
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", wheel)
    f:Hide()
    T.reader = f
    return f
end

function NAV.TL.layoutReader()
    local T = NAV.TL
    local f = T.reader
    if not f then
        return
    end
    local h = 20
    if f.body and f.body.GetStringHeight then
        h = math.max(20, f.body:GetStringHeight() or 20)
    end
    f.bodyChild:SetHeight(h + 8)
    f.scroll:SetVerticalScroll(0)
end

function NAV.TL.showQuestText(row)
    if type(row) ~= "table" then
        return
    end
    local T = NAV.TL
    T.readingText = true
    local ok, err = pcall(function()
        local f = T.ensureReader()
        local qid = asNumber(row.questID)
        local title = tostring(row.title or (qid and ("Quest " .. qid) or "Quest"))
        local head = title
        if row.level then
            head = "L" .. tostring(row.level) .. "  " .. title
        end
        if row.isElite then
            head = head .. "  |cffff8000+|r"
        end
        f.head:SetText(head)
        local body, src = T.questTextBody(row)
        T.lastText = { qid = qid, src = src, body = body }
        f.body:SetText(body)
        if src == "log" then
            f.sub:SetText("From your quest log")
        elseif src == "Questie" then
            f.sub:SetText("From Questie")
        elseif src == "ForeverDB" then
            f.sub:SetText("From ForeverDB")
        else
            f.sub:SetText("")
        end
        if GameTooltip then
            GameTooltip:Hide()
        end
        f:Show()
        if f.Raise then
            f:Raise()
        end
        T.layoutReader()
    end)
    T.readingText = false
    if not ok then
        log("quest text error: " .. tostring(err))
    end
end

function NAV.TL.paintQuest(groups)
    local T = NAV.TL
    local c = T.lanes.quest.content
    local y, n, count = 0, 0, 0
    local seen = {}
    local suggest = T.questSuggest or NAV.suggest
    local zones = {}
    local openKey, firstKey
    for _, g in ipairs(groups) do
        local list = {}
        for _, row in ipairs(g.rows or {}) do
            local qid = row.questID
            if qid and not seen[qid] and not questReadyForTurnIn(row) and (T.tab ~= "class" or T.isClassQuest(qid)) then
                seen[qid] = true
                list[#list + 1] = row
            end
        end
        if #list > 0 then
            local label = g.zone
            if type(label) ~= "string" or strtrim(label) == "" then
                label = T.zoneOf(list[1])
            end
            local k = "quest:" .. tostring(g.key or label)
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
    for _, z in ipairs(zones) do
        count = count + #z.list
        n = n + 1
        local h = T.row("quest", n)
        T.place(h, y, 22)
        local open = T.paintOpenHead(h, z.key, z.label, z.current, #z.list, z.key == openKey)
        y = y - 25
        if open then
            for _, row in ipairs(z.list) do
                local qid = row.questID
                n = n + 1
                local r = T.row("quest", n)
                T.place(r, y - 1, 26)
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
                if r.bar then
                    r.bar:Hide()
                end
                local zname = T.zoneOf(row)
                local lines = {}
                for _, o in ipairs(row.objectives or {}) do
                    lines[#lines + 1] = (o.finished and "|cff1eff00" or "|cffffffff") .. tostring(o.text or "") .. "|r"
                end
                r.tlTip = tostring(row.title) .. "  (" .. zname .. ")" .. (#lines > 0 and ("\n" .. table.concat(lines, "\n")) or "") ..
                    "\nClick: add to the trip and route to the next objective. Right-click: menu (Suppress)." ..
                    "\nShift-click: read the full quest text."
                y = y - 28
            end
        end
    end
    if count == 0 then
        n = n + 1
        local r = T.row("quest", n)
        T.place(r, y, 30)
        r.lvl:Hide()
        r.title:ClearAllPoints()
        r.title:SetPoint("LEFT", r, "LEFT", 6, 0)
        r.title:SetPoint("RIGHT", r, "RIGHT", -4, 0)
        r.title:SetText("|cffaaaaaa" .. (T.tab == "class" and "No class quests in progress." or "Nothing in progress.") .. "|r")
        r.info:SetText("")
        y = y - 32
    end
    T.hideFrom("quest", n)
    c:SetHeight(math.max(10, -y + 4))
    T.syncThumb(T.lanes.quest)
    return count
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
        e.zname = T.zoneOf(e.row)
        e.zkey = questZoneKey(e.zname) or "unknown"
        e.here = isHere[e.zkey] and true or false
    end
    local buckets, order = {}, {}
    for _, e in ipairs(list) do
        local g = buckets[e.zkey]
        if not g then
            g = { key = e.zkey, name = e.zname, here = e.here, rows = {} }
            buckets[e.zkey] = g
            order[#order + 1] = g
        end
        if e.here then
            g.here = true
        end
        g.rows[#g.rows + 1] = e
    end
    table.sort(order, function(a, b)
        if a.here ~= b.here then
            return a.here
        end
        local ua = a.name == QUESTLOG_UNKNOWN_ZONE
        local ub = b.name == QUESTLOG_UNKNOWN_ZONE
        if ua ~= ub then
            return not ua
        end
        return string.lower(a.name or "") < string.lower(b.name or "")
    end)
    local suggest = T.questSuggest or NAV.suggest
    local starQid, openKey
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
    for _, g in ipairs(order) do
        for _, e in ipairs(g.rows) do
            if e.it.qid == starQid then
                openKey = "turn:" .. tostring(g.key)
            end
        end
    end
    if not openKey and #order > 0 then
        openKey = "turn:" .. tostring(order[1].key)
    end
    local y, n, best = 0, 0, 0
    for _, g in ipairs(order) do
        local k = "turn:" .. tostring(g.key)
        n = n + 1
        local h = T.row("turn", n)
        T.place(h, y, 22)
        local open = T.paintOpenHead(h, k, g.name, g.here, #g.rows, k == openKey)
        y = y - 25
        for _, e in ipairs(g.rows) do
            local it = e.it
            if e.known then
                best = best + (it.xp or 0)
            end
            if open then
                n = n + 1
                local r = T.row("turn", n)
                T.place(r, y - 1, 24)
                r.questRow = e.row
                T.setLevel(r.lvl, r.questRow.level)
                r.lvl:ClearAllPoints()
                r.title:SetText(NAV.Mark(it.qid) .. tostring(it.title or ("Quest " .. it.qid)))
                local starred = (it.qid == starQid)
                if e.known then
                    r.info:SetText("|cff1eff00+" .. NAV.comma(it.xp) .. "|r")
                    local ck = NAV.checkFor(r, c)
                    ck.gbcQid = it.qid
                    pcall(ck.SetFrameLevel, ck, (r:GetFrameLevel() or 1) + 3)
                    ck:ClearAllPoints()
                    ck:SetPoint("LEFT", r, "LEFT", 0, 0)
                    NAV.paintCheck(ck, it.qid)
                    ck:Show()
                    r.lvl:SetPoint("LEFT", ck, "RIGHT", 2, 0)
                    T.fitRow(r, starred)
                    r.tlTip = tostring(it.title) .. "  (" .. e.zname .. ")\n+" .. NAV.comma(it.xp) .. " XP (" .. tostring(it.source) .. ")" ..
                        "\nBox: counts toward the level figures below. Click the name: add the turn-in to the trip." ..
                        "\nShift-click: read the full quest text."
                else
                    r.info:SetText("|cffaaaaaadone|r")
                    r.lvl:SetPoint("LEFT", r, "LEFT", 2, 0)
                    T.fitRow(r, starred)
                    r.tlTip = tostring(it.title) .. "  (" .. e.zname .. ")\nXP unknown, not counted. Click: add the turn-in to the trip." ..
                        "\nShift-click: read the full quest text."
                end
                y = y - 26
            end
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
    if not ok then
        log("Three Lanes paint error: " .. tostring(err))
        T.lastError = tostring(err)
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

-- Robin's Lanes:Select(questId). Mark the quest, show the pane, and start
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
    NAV.TL.markSelected(qid)
    -- Existing route start only. Lodestar must not own routing.
    if NAV.on("pickerMode") and NAV.PK and NAV.PK.Open then
        NAV.PK.Open(row, lane)
    elseif QM.clickQuestLogButton then
        QM.clickQuestLogButton({ questRow = row, laneKey = lane }, "LeftButton")
    end
    if NAV.TL.paint then
        pcall(NAV.TL.paint)
    end
    return true
end

