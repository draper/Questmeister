-- Questmeister Popup.lua (Dec 5 2026): the next-step popup, next to what was clicked.
-- Requested: a popup closer to where the player clicks. A click on a Pick Up,
-- Questing or Turn In row or a map pin shows one small panel beside it with
-- the quest title, the same next-step line as the route bar, a line for the zone or the
-- distance, and a dot in the route colour. Neon chrome (shared ApplyNeonChrome, solid fill). One frame, reused. It goes away on a click elsewhere, on Escape, or after about
-- 6 seconds (C_Timer.After, no OnUpdate). While it is up, the guide's refresh updates its text.
local _, QM = ...
local NAV = QM.NAV
local pcallVal = QM.pcallVal

local POP = {}
NAV.Pop = POP

POP.W = 300
POP.STRATA = "FULLSCREEN_DIALOG"    -- above the world map
POP.GAP = 10                 -- space between the clicked element and the popup
POP.MARGIN = 6               -- never closer than this to the screen edge
POP.CURSOR_GAP = 14          -- right of the cursor when there is no frame to sit beside
POP.SECONDS = 6
POP.FONT = "Fonts\\ARIALN.TTF"
POP.BACK = { 0.043, 0.059, 0.078, 0.97 }     -- #0B0F14
POP.EDGE = { 0.17, 0.24, 0.29, 1 }
POP.TEAL = { 0.30, 0.85, 0.90, 1 }
POP.TEX_DOT = "Interface\\AddOns\\Questmeister\\media\\qm-dot"
POP.NAME = "QuestmeisterNextStepPopup"
POP.token = 0
POP.last = {}

local function font(fs, size)
    if not pcall(fs.SetFont, fs, POP.FONT, size, "") then
        pcall(fs.SetFontObject, fs, GameFontHighlightSmall)
    end
    return fs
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
    f.title = font(f:CreateFontString(nil, "OVERLAY"), 12)
    f.title:SetPoint("TOPLEFT", f, "TOPLEFT", 26, -8)
    f.title:SetPoint("TOPRIGHT", f, "TOPRIGHT", -8, -8)
    f.title:SetJustifyH("LEFT")
    f.title:SetTextColor(0.62, 0.70, 0.76)
    f.step = font(f:CreateFontString(nil, "OVERLAY"), 13)
    f.step:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -4)
    f.step:SetPoint("TOPRIGHT", f.title, "BOTTOMRIGHT", 0, -4)
    f.step:SetJustifyH("LEFT")
    f.step:SetTextColor(0.93, 0.96, 0.98)
    f.extra = font(f:CreateFontString(nil, "OVERLAY"), 11)
    f.extra:SetPoint("TOPLEFT", f.step, "BOTTOMLEFT", 0, -3)
    f.extra:SetPoint("TOPRIGHT", f.step, "BOTTOMRIGHT", 0, -3)
    f.extra:SetJustifyH("LEFT")
    f.extra:SetTextColor(POP.TEAL[1], POP.TEAL[2], POP.TEAL[3])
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
    f:SetScript("OnEnter", function(self)
        if QM.SetNeonState then
            QM.SetNeonState(self, "hover")
        end
    end)
    f:SetScript("OnLeave", function(self)
        if QM.SetNeonState then
            QM.SetNeonState(self, "idle")
        end
    end)
    -- Escape closes it with the other special frames.
    if type(UISpecialFrames) == "table" then
        table.insert(UISpecialFrames, POP.NAME)
    end
    -- A click anywhere else closes it. GLOBAL_MOUSE_DOWN where the client has it; on a client
    -- without it, an invisible catcher under the popup takes the click instead.
    f:SetScript("OnEvent", function(self, event)
        if event == "GLOBAL_MOUSE_DOWN" and self:IsShown() and not (self.IsMouseOver and self:IsMouseOver()) then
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
    f.step:SetText(step)
    f.extra:SetText(extra)
    f.dot:SetVertexColor(color[1], color[2], color[3], 1)
    local h = 8 + (f.title:GetStringHeight() or 12) + 4 + (f.step:GetStringHeight() or 13) + 8
    if extra ~= "" then
        h = h + 3 + (f.extra:GetStringHeight() or 11)
    end
    f:SetHeight(h)
    POP.text = { quest = quest, step = step, extra = extra }
    return true, h
end

function POP.enabled()
    return NAV.on("navPopup")
end

-- Show it beside `anchor` (a frame) or, with no usable frame, beside the cursor.
function POP.Show(anchor)
    if not POP.enabled() then
        return false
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
    local left, top, flipped = POP.place(rect, POP.W, h, sw, sh)
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
    POP.last = { left = left, top = top, w = POP.W, h = h, flipped = flipped, source = source }
    POP.token = POP.token + 1      -- any timer from an earlier show no longer applies
    local mine = POP.token
    f:Show()
    local c = catcher()
    if c then
        c:Show()
    end
    if C_Timer and C_Timer.After then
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
