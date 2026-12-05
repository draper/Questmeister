-- Questmeister NavBar.lua (0.2.1 work, Dec 5 2026): the active route bar, direction B.
local _, QM = ...
local NAV = QM.NAV

-- A flat hairline bar docked top-center, about 32 px down: clear of the middle of the world
-- view and of the action bars. A three-dot glyph to the left of the route number, the target, distance and compass,
-- where the spot came from, and a dotted progress track along the bottom edge. Its X only
-- hides the bar; the route keeps going (Clear on the route strip, or a new pick, ends it).
-- No OnUpdate: the bar changes only when someone calls NAV.Bar.Update.
local B = { dots = {} }
NAV.Bar = B
B.W, B.H, B.TOP = 380, 26, -32
B.TRACK_STEP, B.TRACK_DOT = 7, 3
B.FONT = "Fonts\\ARIALN.TTF"
B.OFF = { 0.18, 0.21, 0.26 }

local function font(fs, size, flags)
    if not pcall(fs.SetFont, fs, B.FONT, size, flags or "") then
        fs:SetFontObject(GameFontHighlightSmall)
    end
    return fs
end

function B.ensure()
    if B.frame then
        return B.frame
    end
    local f = CreateFrame("Frame", "QuestmeisterNavBar", UIParent)
    f:SetSize(B.W, B.H)
    f:SetPoint("TOP", UIParent, "TOP", 0, B.TOP)
    f:SetFrameStrata("HIGH")
    f:EnableMouse(true)
    f.back = f:CreateTexture(nil, "BACKGROUND")
    f.back:SetAllPoints(f)
    f.back:SetColorTexture(0.04, 0.05, 0.075, 0.94)
    f.hair = f:CreateTexture(nil, "BORDER")
    f.hair:SetPoint("TOPLEFT")
    f.hair:SetPoint("TOPRIGHT")
    f.hair:SetHeight(1)
    f.hair:SetColorTexture(0.17, 0.21, 0.27, 1)
    f.glyph = NAV.PK.makeGlyph(f)
    f.glyph:SetPoint("LEFT", f, "LEFT", 8, 0)
    f.badgeEdge = f:CreateTexture(nil, "ARTWORK", nil, 1)
    f.badgeEdge:SetTexture("Interface\\AddOns\\Questmeister\\media\\qm-diamond")
    f.badgeEdge:SetSize(22, 22)
    f.badgeEdge:SetPoint("LEFT", f.glyph, "RIGHT", 6, 0)
    f.badgeEdge:SetVertexColor(0.05, 0.07, 0.10, 1)
    f.badge = f:CreateTexture(nil, "ARTWORK", nil, 2)
    f.badge:SetTexture("Interface\\AddOns\\Questmeister\\media\\qm-diamond")
    f.badge:SetSize(19, 19)
    f.badge:SetPoint("CENTER", f.badgeEdge, "CENTER")
    f.num = font(f:CreateFontString(nil, "OVERLAY"), 12)
    f.num:SetPoint("CENTER", f.badgeEdge, "CENTER", 0, 0)
    f.num:SetTextColor(0.04, 0.06, 0.09)
    f.close = CreateFrame("Button", nil, f)
    f.close:SetSize(16, 16)
    f.close:SetPoint("RIGHT", f, "RIGHT", -5, 0)
    f.close.t = font(f.close:CreateFontString(nil, "OVERLAY"), 13)
    f.close.t:SetPoint("CENTER")
    f.close.t:SetText("x")
    f.close.t:SetTextColor(0.6, 0.65, 0.72)
    f.close:SetScript("OnClick", function()
        B.closed = true
        f:Hide()
    end)
    f.close:SetScript("OnEnter", function(self)
        if GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:SetText("Hide this bar. The route keeps going; Clear on the route strip ends it.", 1, 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    f.close:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    f.tag = font(f:CreateFontString(nil, "OVERLAY"), 10)
    f.tag:SetPoint("RIGHT", f.close, "LEFT", -6, 0)
    f.tag:SetTextColor(0.5, 0.55, 0.63)
    f.dist = font(f:CreateFontString(nil, "OVERLAY"), 14)
    f.dist:SetPoint("RIGHT", f.tag, "LEFT", -8, 0)
    f.dist:SetTextColor(1, 1, 1)
    f.title = font(f:CreateFontString(nil, "OVERLAY"), 14)
    f.title:SetPoint("LEFT", f.badgeEdge, "RIGHT", 6, 0)
    f.title:SetPoint("RIGHT", f.dist, "LEFT", -8, 0)
    f.title:SetJustifyH("LEFT")
    if f.title.SetWordWrap then
        f.title:SetWordWrap(false)
    end
    f.title:SetTextColor(1, 1, 1)
    local n = math.floor(B.W / B.TRACK_STEP)
    for i = 1, n do
        local d = f:CreateTexture(nil, "ARTWORK")
        d:SetSize(B.TRACK_DOT, 2)
        d:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", (i - 1) * B.TRACK_STEP + 2, 0)
        B.dots[i] = d
    end
    f:SetScript("OnEnter", function(self)
        if GameTooltip and B.tip then
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:SetText(B.tip, 1, 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    f:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    f:Hide()
    B.frame = f
    return f
end

-- info: { num, color, title, dist (text), tag, progress (0..1), tip }.
-- A new route (fresh = true) brings back a bar the player closed.
function B.Update(info, fresh)
    if type(info) ~= "table" then
        return
    end
    if fresh then
        B.closed = false
    end
    if B.closed then
        return
    end
    local f = B.ensure()
    local c = info.color or { 1, 1, 1 }
    f.badge:SetVertexColor(c[1], c[2], c[3], 1)
    if f.glyph then
        f.glyph:SetColor(c)
    end
    f.num:SetText(tostring(info.num or ""))
    f.title:SetText(tostring(info.title or ""))
    f.dist:SetText(tostring(info.dist or ""))
    f.tag:SetText(string.upper(tostring(info.tag or "")))
    local p = math.max(0, math.min(1, tonumber(info.progress) or 0))
    local lit = math.floor(p * #B.dots + 0.5)
    for i, d in ipairs(B.dots) do
        if i <= lit then
            d:SetColorTexture(c[1], c[2], c[3], 1)
        else
            d:SetColorTexture(B.OFF[1], B.OFF[2], B.OFF[3], 1)
        end
    end
    B.tip = info.tip
    B.last = info
    f:Show()
end

function B.Hide()
    B.tip = nil
    B.last = nil
    if B.frame then
        B.frame:Hide()
    end
end
