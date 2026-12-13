-- Questmeister Popup.lua (Dec 5 2026): the next-step popup, next to what was clicked.
-- Requested: a popup closer to where the player clicks. A click on a Pick Up,
-- Questing or Turn In row or a map pin shows one small panel beside it with
-- the quest title, the same next-step line as the route bar, a line for the zone or the
-- distance, and a dot in the route colour. Neon chrome (shared ApplyNeonChrome, solid fill). One frame, reused. It goes away on a click elsewhere or on Escape; a row popup also
-- closes when the same row is clicked again, and a map pin popup after about 6 seconds
-- (C_Timer.After, no OnUpdate). 0.2.7.6. While it is up, the guide's refresh updates its text.
local _, QM = ...
local NAV = QM.NAV
local pcallVal = QM.pcallVal

local POP = {}
NAV.Pop = POP

POP.W = 340                     -- 0.2.7.5: wider card so the objective wraps to two lines, not the edge
POP.PAD_L = 26                  -- text left edge (after the dot)
POP.PAD_R = 12
POP.PAD_T = 10
POP.PAD_B = 10
POP.STRATA = "FULLSCREEN_DIALOG"    -- above the world map
POP.GAP = 10                 -- space between the clicked element and the popup
POP.MARGIN = 6               -- never closer than this to the screen edge
POP.CURSOR_GAP = 14          -- right of the cursor when there is no frame to sit beside
POP.SECONDS = 6
POP.FONT = "Fonts\\ARIALN.TTF"
POP.BACK = { 0.043, 0.059, 0.078, 0.97 }     -- #0B0F14
POP.NAVY = { 0.031, 0.055, 0.102, 1 }        -- 0.2.7.5: solid navy #080E1A, fully opaque
POP.ZONE = { 135 / 255, 204 / 255, 255 / 255 } -- #87CCFF
POP.GLOW_OUT = 8                -- 0.2.7.5: tighter glow (was 24) so it does not blur the text
POP.TITLE_SIZE = 15
POP.PROG_SIZE = 18
POP.STEP_SIZE = 14
POP.ZONE_SIZE = 12
POP.STEP_LINES = 2
POP.EDGE = { 0.17, 0.24, 0.29, 1 }
POP.TEAL = { 0.30, 0.85, 0.90, 1 }
POP.TEX_DOT = "Interface\\AddOns\\Questmeister\\media\\qm-dot"
POP.NAME = "QuestmeisterNextStepPopup"
POP.token = 0
POP.last = {}

local function font(fs, size, flags)
    if not pcall(fs.SetFont, fs, POP.FONT, size, flags or "") then
        pcall(fs.SetFontObject, fs, GameFontHighlightSmall)
    end
    -- 0.2.7.5: outline plus a soft shadow so the text stays readable
    if fs.SetShadowColor then
        pcall(fs.SetShadowColor, fs, 0, 0, 0, 0.9)
        pcall(fs.SetShadowOffset, fs, 1, -1)
    end
    return fs
end

-- Tighter glow on the card only (0.2.7.5). The shared glow is a 9-slice that
-- reaches 24 px outside the frame and 8 px inside it, over the padding. Here the
-- same slices reach POP.GLOW_OUT px outside and stop at the frame edge, so the
-- bloom stays off the text. Same layout as Chrome.lua placeNine.
function POP.tightenGlow(f)
    local neo = f and f._neon
    if not (neo and type(neo.glow) == "table" and #neo.glow >= 8) then
        return
    end
    local o = POP.GLOW_OUT
    local xe = { { "LEFT", -o }, { "LEFT", 0 }, { "RIGHT", 0 }, { "RIGHT", o } }
    local ye = { { "TOP", o }, { "TOP", 0 }, { "BOTTOM", 0 }, { "BOTTOM", -o } }
    local cells = { { 1, 1 }, { 1, 2 }, { 1, 3 }, { 2, 1 }, { 2, 3 }, { 3, 1 }, { 3, 2 }, { 3, 3 } }
    for n, cell in ipairs(cells) do
        local tx = neo.glow[n]
        local row, col = cell[1], cell[2]
        local x0, x1, y0, y1 = xe[col], xe[col + 1], ye[row], ye[row + 1]
        if tx then
            tx:ClearAllPoints()
            tx:SetPoint("TOPLEFT", f, y0[1] .. x0[1], x0[2], y0[2])
            tx:SetPoint("BOTTOMRIGHT", f, y1[1] .. x1[1], x1[2], y1[2])
        end
    end
    neo.popTight = true
end

-- Objective progress of the guided quest as "have/need", or nil.
function POP.progressText()
    local G = NAV.G
    local st = G and G.st
    local qid = st and st.qid
    if not qid then
        return nil
    end
    local list = C_QuestLog and C_QuestLog.GetQuestObjectives and pcallVal(C_QuestLog.GetQuestObjectives, qid)
    if type(list) ~= "table" or #list == 0 then
        return nil
    end
    local have, need = 0, 0
    for _, o in ipairs(list) do
        if type(o) == "table" then
            local a, b = tonumber(o.numFulfilled), tonumber(o.numRequired)
            if not (a and b) then
                local ta, tb = tostring(o.text or ""):match("(%d+)%s*/%s*(%d+)")
                a, b = tonumber(ta), tonumber(tb)
            end
            if o.finished and not (b and b > 0) then
                a, b = 1, 1
            end
            have = have + (a or 0)
            need = need + (b or 0)
        end
    end
    if need <= 0 then
        return nil
    end
    return tostring(have) .. "/" .. tostring(need)
end

-- ------------------------------------------------------------------ text
-- Quest title, next-step line (the bar's title), a zone or distance line, route colour.
function POP.content()
    local G, PK = NAV.G, NAV.PK
    local info
    if G and G.Active and G.Active() and G.BarInfo then
        info = G.BarInfo()
    end
    info = info or (NAV.Bar and NAV.Bar.last)
    if type(info) ~= "table" then
        return nil
    end
    local quest = info.quest or (PK and PK.target and PK.target.title) or ""
    local extra = tostring(info.dist or "")
    if extra == "here" or info.tag == "NO LOCATION" then
        extra = ""
    end
    return tostring(quest), tostring(info.title or ""), extra, info.color or (PK and PK.COLORS and PK.COLORS[1]) or POP.TEAL
end

-- ------------------------------------------------------------------ placement
-- Pure geometry, in UIParent units. rect = { left, right, top, bottom } of what was clicked.
-- To the right of it (POP.GAP), or to the left when it would run off the screen; centred on it
-- vertically; kept inside the screen. Returns left, top and whether it flipped.
function POP.place(rect, w, h, screenW, screenH)
    local m = POP.MARGIN
    local left = rect.right + POP.GAP
    local flipped = false
    if left + w > screenW - m then
        left = rect.left - POP.GAP - w
        flipped = true
    end
    left = math.max(m, math.min(left, screenW - w - m))
    local top = (rect.top + rect.bottom) / 2 + h / 2
    top = math.max(h + m, math.min(top, screenH - m))
    return left, top, flipped
end

-- 0.2.7.5 (Robin, Dec 13 2026): the card opens beside the row, outside the Three
-- Lanes panel, never over the Questing column. `panel` is the panel rectangle.
-- Right of the panel when it fits on screen, else left of it, lined up with the
-- row vertically; kept on screen. With no room on either side it goes under the
-- row, or above it when there is no room below. `panel` nil: the old placement.
function POP.placeBeside(rect, panel, w, h, screenW, screenH, colLeft)
    if not panel then
        return POP.place(rect, w, h, screenW, screenH)
    end
    local m, gap = POP.MARGIN, POP.GAP
    local mid = (rect.top + rect.bottom) / 2
    local function clampTop(top)
        return math.max(h + m, math.min(top, screenH - m))
    end
    if panel.right + gap + w <= screenW - m then
        return panel.right + gap, clampTop(mid + h / 2), false, "right"
    end
    if panel.left - gap - w >= m then
        return panel.left - gap - w, clampTop(mid + h / 2), true, "left"
    end
    -- No room beside the panel: stay in the row's own column, under the row or
    -- above it, so the card never covers the next column. The caller narrows the
    -- card to the column width (POP.COL_W) for this case.
    local left = math.max(m, math.min(rect.left - 2, screenW - w - m))
    if colLeft then
        left = math.max(m, math.min(colLeft, screenW - w - m))
    end
    if rect.bottom - gap - h >= m then
        return left, rect.bottom - gap, false, "below"
    end
    if rect.top + gap + h <= screenH - m then
        return left, rect.top + gap + h, false, "above"
    end
    return left, clampTop(rect.bottom - gap), false, "below"
end

-- Left edge and width of the column that holds `rect`, from the panel rectangle.
-- Three columns of NAV.TL.COLW with NAV.TL.GAP between, 14 px in from the panel.
function POP.columnOf(rect, panel)
    local T = NAV.TL or {}
    local colW, gap = T.COLW or 270, T.GAP or 11
    local mid = (rect.left + rect.right) / 2
    local best, bestD = panel.left + 14, nil
    for n = 0, 2 do
        local l = panel.left + 14 + n * (colW + gap)
        local d = math.abs(mid - (l + colW / 2))
        if not bestD or d < bestD then
            best, bestD = l, d
        end
    end
    return best, colW
end

-- Which side the card would take, and the width to use, before it is painted.
function POP.sideFor(rect, panel, screenW)
    if not panel then
        return nil, POP.W
    end
    local m, gap = POP.MARGIN, POP.GAP
    if panel.right + gap + POP.W <= screenW - m or panel.left - gap - POP.W >= m then
        return "beside", POP.W
    end
    local _, colW = POP.columnOf(rect, panel)
    return "column", colW
end

-- The clicked frame's rectangle in UIParent units, or nil when it has none yet.
local function frameRect(anchor)
    if not (anchor and anchor.GetLeft and anchor.GetRight and anchor.GetTop and anchor.GetBottom) then
        return nil
    end
    local l, r, t, b = anchor:GetLeft(), anchor:GetRight(), anchor:GetTop(), anchor:GetBottom()
    if not (type(l) == "number" and type(r) == "number" and type(t) == "number" and type(b) == "number") then
        return nil
    end
    local k = 1
    local es, us = anchor.GetEffectiveScale and anchor:GetEffectiveScale(), UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()
    if type(es) == "number" and type(us) == "number" and us > 0 then
        k = es / us
    end
    return { left = l * k, right = r * k, top = t * k, bottom = b * k }
end

-- No frame to sit beside: the cursor, in UIParent units.
local function cursorRect()
    if not GetCursorPosition then
        return nil
    end
    local x, y = GetCursorPosition()
    local us = UIParent.GetEffectiveScale and UIParent:GetEffectiveScale() or 1
    if type(x) ~= "number" or type(y) ~= "number" or not (us and us > 0) then
        return nil
    end
    x, y = x / us, y / us
    return { left = x - POP.CURSOR_GAP + POP.GAP, right = x + POP.CURSOR_GAP - POP.GAP, top = y, bottom = y }
end

-- ------------------------------------------------------------------ frame
function POP.ensure()
    if POP.frame then
        return POP.frame
    end
    local f = CreateFrame("Frame", POP.NAME, UIParent)
    f:SetSize(POP.W, 60)
    f:SetFrameStrata(POP.STRATA)
    f:SetFrameLevel(200)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:Hide()
    local e = POP.EDGE
    f.edge = f:CreateTexture(nil, "BACKGROUND", nil, 0)
    f.edge:SetAllPoints(f)
    f.edge:SetColorTexture(e[1], e[2], e[3], e[4])          -- the 1 px border: this shows around the inset back
    f.back = f:CreateTexture(nil, "BACKGROUND", nil, 1)
    f.back:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    f.back:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
    f.back:SetColorTexture(POP.BACK[1], POP.BACK[2], POP.BACK[3], POP.BACK[4])
    f.accent = f:CreateTexture(nil, "BORDER")
    f.accent:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    f.accent:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 1, 1)
    f.accent:SetWidth(2)
    f.accent:SetColorTexture(POP.TEAL[1], POP.TEAL[2], POP.TEAL[3], 1)
    f.dotRing = f:CreateTexture(nil, "ARTWORK", nil, 1)
    f.dotRing:SetTexture(POP.TEX_DOT)
    f.dotRing:SetSize(11, 11)
    f.dotRing:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -9)
    f.dotRing:SetVertexColor(0.043, 0.059, 0.078, 1)
    f.dot = f:CreateTexture(nil, "ARTWORK", nil, 2)
    f.dot:SetTexture(POP.TEX_DOT)
    f.dot:SetSize(8, 8)
    f.dot:SetPoint("CENTER", f.dotRing, "CENTER")
    -- 0.2.7.5 (Robin, Dec 13 2026): readable card. Title 15 px bold white, progress
    -- as a large figure on the right, objective 14 px over up to two lines, zone
    -- line 12 px #87CCFF, on a solid navy backing.
    f.prog = font(f:CreateFontString(nil, "OVERLAY"), POP.PROG_SIZE, "OUTLINE")
    f.prog:SetPoint("TOPRIGHT", f, "TOPRIGHT", -POP.PAD_R, -POP.PAD_T + 1)
    f.prog:SetJustifyH("RIGHT")
    f.prog:SetTextColor(1, 1, 1)
    f.title = font(f:CreateFontString(nil, "OVERLAY"), POP.TITLE_SIZE, "OUTLINE")
    f.title:SetPoint("TOPLEFT", f, "TOPLEFT", POP.PAD_L, -POP.PAD_T)
    f.title:SetPoint("RIGHT", f.prog, "LEFT", -8, 0)
    f.title:SetJustifyH("LEFT")
    if f.title.SetMaxLines then
        f.title:SetMaxLines(1)
    end
    f.title:SetTextColor(1, 1, 1)
    f.step = font(f:CreateFontString(nil, "OVERLAY"), POP.STEP_SIZE, "OUTLINE")
    f.step:SetPoint("TOPLEFT", f, "TOPLEFT", POP.PAD_L, -POP.PAD_T)
    f.step:SetPoint("RIGHT", f, "RIGHT", -POP.PAD_R, 0)
    f.step:SetJustifyH("LEFT")
    if f.step.SetWordWrap then
        f.step:SetWordWrap(true)
    end
    if f.step.SetMaxLines then
        f.step:SetMaxLines(POP.STEP_LINES)
    end
    f.step:SetTextColor(1, 1, 1)
    f.extra = font(f:CreateFontString(nil, "OVERLAY"), POP.ZONE_SIZE, "OUTLINE")
    f.extra:SetPoint("TOPLEFT", f.step, "BOTTOMLEFT", 0, -4)
    f.extra:SetPoint("RIGHT", f, "RIGHT", -POP.PAD_R, 0)
    f.extra:SetJustifyH("LEFT")
    if f.extra.SetMaxLines then
        f.extra:SetMaxLines(1)
    end
    f.extra:SetTextColor(POP.ZONE[1], POP.ZONE[2], POP.ZONE[3])
    f.dotRing:ClearAllPoints()
    f.dotRing:SetPoint("LEFT", f.title, "LEFT", -16, 0)
    if f.edge then
        f.edge:Hide()
    end
    if f.back then
        f.back:Hide()
    end
    if f.accent then
        f.accent:Hide()
    end
    if QM.ApplyNeonChrome then
        QM.ApplyNeonChrome(f, { fill = "solid", state = "idle" })
    end
    POP.tightenGlow(f)
    -- solid navy backing, fully opaque, above the chrome fill and under the rim
    f.navy = f:CreateTexture(nil, "BACKGROUND", nil, 2)
    f.navy:SetPoint("TOPLEFT", f, "TOPLEFT", 3, -3)
    f.navy:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -3, 3)
    f.navy:SetColorTexture(POP.NAVY[1], POP.NAVY[2], POP.NAVY[3], 1)
    f:SetScript("OnEnter", function(self)
        if QM.SetNeonState then
            QM.SetNeonState(self, "hover")
        end
        POP.tightenGlow(self)
    end)
    f:SetScript("OnLeave", function(self)
        if QM.SetNeonState then
            QM.SetNeonState(self, "idle")
        end
        POP.tightenGlow(self)
    end)
    -- Escape closes it with the other special frames.
    if type(UISpecialFrames) == "table" then
        table.insert(UISpecialFrames, POP.NAME)
    end
    -- A click anywhere else closes it. GLOBAL_MOUSE_DOWN where the client has it; on a client
    -- without it, an invisible catcher under the popup takes the click instead.
    f:SetScript("OnEvent", function(self, event)
        if event == "GLOBAL_MOUSE_DOWN" and self:IsShown() and not (self.IsMouseOver and self:IsMouseOver()) then
            -- 0.2.7.6: a press on the row that opened it is left for that row's click,
            -- which toggles the popup closed (POP.Show).
            if POP.pressOnOwnRow() then
                return
            end
            POP.Hide("click elsewhere")
        end
    end)
    POP.globalClick = pcall(f.RegisterEvent, f, "GLOBAL_MOUSE_DOWN") and true or false
    f:SetScript("OnHide", function()
        POP.token = POP.token + 1     -- a pending 6 s timer no longer applies
        if POP.catcher then
            POP.catcher:Hide()
        end
    end)
    POP.frame = f
    return f
end

local function catcher()
    if POP.globalClick or POP.catcher then
        return POP.catcher
    end
    local c = CreateFrame("Button", nil, UIParent)
    c:SetAllPoints(UIParent)
    c:SetFrameStrata(POP.STRATA)
    c:SetFrameLevel(150)
    c:RegisterForClicks("AnyDown")
    c:SetScript("OnClick", function()
        POP.Hide("click elsewhere")
    end)
    c:Hide()
    POP.catcher = c
    return c
end

-- ------------------------------------------------------------------ show, update, hide
local function paint(f)
    local quest, step, extra, color = POP.content()
    if not step then
        return false
    end
    f.title:SetText(quest)
    local prog = POP.progressText()
    f.prog:SetText(prog or "")
    if prog then
        f.prog:Show()
    else
        f.prog:Hide()
    end
    f.step:SetText(step)
    f.extra:SetText(extra)
    f.dot:SetVertexColor(color[1], color[2], color[3], 1)
    local titleH = math.max(f.title:GetStringHeight() or 0, POP.TITLE_SIZE, prog and (f.prog:GetStringHeight() or POP.PROG_SIZE) or 0)
    -- the objective sits under the title line and wraps to two lines
    f.step:ClearAllPoints()
    f.step:SetPoint("TOPLEFT", f, "TOPLEFT", POP.PAD_L, -(POP.PAD_T + titleH + 5))
    f.step:SetPoint("RIGHT", f, "RIGHT", -POP.PAD_R, 0)
    local stepH = f.step:GetStringHeight() or POP.STEP_SIZE
    local h = POP.PAD_T + titleH + 5 + stepH + POP.PAD_B
    if extra ~= "" then
        h = h + 4 + (f.extra:GetStringHeight() or POP.ZONE_SIZE)
    end
    f:SetHeight(h)
    POP.text = { quest = quest, step = step, extra = extra, prog = prog }
    return true, h
end

function POP.enabled()
    return NAV.on("navPopup")
end

-- 0.2.7.6 (Robin, Dec 13 2026): a popup opened by a row click stays up while it is
-- read. It closes on Esc, on a click elsewhere, or when the same row is clicked
-- again. Map pin popups keep the 6 s timer.
POP.SAME_CLICK = 0.5     -- seconds: a close and the click that follows it are one click

local function now()
    return (GetTime and GetTime()) or 0
end

-- Key of the quest row `anchor`, or nil when it is not a quest row (a map pin).
function POP.rowKey(anchor)
    local row = type(anchor) == "table" and anchor.questRow or nil
    local qid = type(row) == "table" and (row.questID or row.qid) or nil
    if not qid then
        return nil
    end
    return tostring(anchor.laneKey or "") .. ":" .. tostring(qid)
end

function POP.pressOnOwnRow()
    local a = POP.anchor
    if not (POP.anchorKey and a and a.IsMouseOver and a:IsMouseOver()) then
        return false
    end
    return POP.rowKey(a) == POP.anchorKey
end

-- Show it beside `anchor` (a frame) or, with no usable frame, beside the cursor.
function POP.Show(anchor)
    if not POP.enabled() then
        return false
    end
    local key = POP.rowKey(anchor)
    if key then
        if POP.IsShown() and POP.anchorKey == key then
            POP.closedKey = nil
            POP.Hide("same row")
            return false
        end
        if (not POP.IsShown()) and POP.closedKey == key and POP.closedAt and (now() - POP.closedAt) <= POP.SAME_CLICK then
            -- the press of this click already closed it: do not open it again
            POP.closedKey = nil
            return false
        end
    end
    local ok, shown = pcall(POP.show, anchor)
    if not ok then
        POP.err = tostring(shown)
        if not POP.errSaid then
            POP.errSaid = true
            NAV.P("next-step popup error: " .. POP.err)
        end
        return false
    end
    return shown
end

function POP.show(anchor)
    local f = POP.ensure()
    -- 0.2.7.5: pick the card width before painting, since the objective wraps to it
    local rect0, source0 = frameRect(anchor), "anchor"
    if not rect0 then
        rect0, source0 = cursorRect(), "cursor"
    end
    local sw0 = UIParent:GetWidth()
    local panel0 = source0 == "anchor" and frameRect(NAV.TL and NAV.TL.frame) or nil
    if panel0 and rect0 and not (rect0.left >= panel0.left - 1 and rect0.right <= panel0.right + 1) then
        panel0 = nil
    end
    local _, wantW = POP.sideFor(rect0, panel0, type(sw0) == "number" and sw0 or 0)
    f:SetWidth(wantW or POP.W)
    local painted, h = paint(f)
    if not painted then
        return false
    end
    local rect, source = frameRect(anchor), "anchor"
    if not rect then
        rect, source = cursorRect(), "cursor"
    end
    local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
    if not (rect and type(sw) == "number" and type(sh) == "number") then
        return false
    end
    local panel = source == "anchor" and frameRect(NAV.TL and NAV.TL.frame) or nil
    if panel and not (rect.left >= panel.left - 1 and rect.right <= panel.right + 1) then
        panel = nil     -- pins and other frames outside the panel keep the old placement
    end
    local pw = f:GetWidth() or POP.W
    local colLeft = panel and POP.columnOf(rect, panel) or nil
    local left, top, flipped, side = POP.placeBeside(rect, panel, pw, h, sw, sh, colLeft)
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
    POP.last = { left = left, top = top, w = pw, h = h, flipped = flipped, source = source, side = side }
    POP.token = POP.token + 1      -- any timer from an earlier show no longer applies
    local mine = POP.token
    POP.anchor = anchor
    POP.anchorKey = POP.rowKey(anchor)
    POP.closedKey = nil
    f:Show()
    local c = catcher()
    if c then
        c:Show()
    end
    -- 0.2.7.6: only a map pin popup closes by itself after 6 s
    if not POP.anchorKey and C_Timer and C_Timer.After then
        C_Timer.After(POP.SECONDS, function()
            if POP.token == mine then
                POP.Hide("timeout")
            end
        end)
    end
    return true
end

-- The guide moved on (or the quest log changed): follow it while the popup is up.
function POP.Update()
    local f = POP.frame
    if not (f and f:IsShown()) then
        return
    end
    if not paint(f) then
        POP.Hide("route ended")
    end
end

function POP.Hide(why)
    POP.hidden = why
    if why ~= "same row" and POP.anchorKey and POP.IsShown() then
        -- closed by the press on its own row (click elsewhere decided before the row
        -- knew): remember it so the click that follows does not open it again
        if POP.pressOnOwnRow() then
            POP.closedKey, POP.closedAt = POP.anchorKey, now()
        end
    end
    if not POP.IsShown() then
        POP.anchorKey = nil
    end
    local f = POP.frame
    if f and f:IsShown() then
        f:Hide()
    end
    if POP.catcher then
        POP.catcher:Hide()
    end
end

function POP.IsShown()
    return POP.frame and POP.frame:IsShown() and true or false
end
