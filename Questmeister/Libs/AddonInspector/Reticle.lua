-- Addon Inspector drag reticle picker. The only way to pick a frame.
-- Drag the reticle from beside the panel title and release over anything, or
-- click it once and then click a frame. Escape or right-click cancels.
-- Follows the cursor on a C_Timer ticker that runs only while picking.
-- The highlight is our own overlay; nothing is written to or hooked on the target.
local lib = AddonInspectorLib
if not lib or lib.loadingMinor ~= 1 then return end

local R = { mode = nil }
lib.Reticle = R
local S

local function own(f) lib.own[f] = true return f end
local function rgba(c) return c[1], c[2], c[3], c[4] or 1 end

local function outline(f, c, px)
    local t = {}
    local spec = { { "TOPLEFT", "TOPRIGHT", nil, px }, { "BOTTOMLEFT", "BOTTOMRIGHT", nil, px }, { "TOPLEFT", "BOTTOMLEFT", px, nil }, { "TOPRIGHT", "BOTTOMRIGHT", px, nil } }
    for _, e in ipairs(spec) do
        local x = f:CreateTexture(nil, "OVERLAY")
        x:SetColorTexture(rgba(c))
        x:SetPoint(e[1]); x:SetPoint(e[2])
        if e[3] then x:SetWidth(e[3]) end
        if e[4] then x:SetHeight(e[4]) end
        t[#t + 1] = x
    end
    return t
end
R.outline = outline

-- Crosshair glyph drawn from plain textures (plus the host ring, if it offers one)
function R.DrawGlyph(f, size)
    S = lib.Style
    if S.ring then
        local ring = f:CreateTexture(nil, "ARTWORK")
        ring:SetTexture(S.ring)
        ring:SetVertexColor(rgba(S.color.rim))
        ring:SetSize(size * 0.72, size * 0.72)
        ring:SetPoint("CENTER")
    else
        local box = CreateFrame("Frame", nil, f)
        own(box)
        box:SetSize(size * 0.56, size * 0.56)
        box:SetPoint("CENTER")
        outline(box, S.color.rim, 1.5)
    end
    local arm = size * 0.2
    local spec = { { 0, size / 2 - arm / 2, 1.5, arm }, { 0, -(size / 2 - arm / 2), 1.5, arm }, { size / 2 - arm / 2, 0, arm, 1.5 }, { -(size / 2 - arm / 2), 0, arm, 1.5 } }
    for _, e in ipairs(spec) do
        local t = f:CreateTexture(nil, "OVERLAY")
        t:SetColorTexture(rgba(S.color.rim))
        t:SetSize(e[3], e[4])
        t:SetPoint("CENTER", f, "CENTER", e[1], e[2])
    end
    local dot = f:CreateTexture(nil, "OVERLAY")
    dot:SetColorTexture(rgba(S.color.probe))
    dot:SetSize(4, 4)
    dot:SetPoint("CENTER")
end

local function ensure()
    if R.cursor then return end
    S = lib.Style
    R.cursor = own(CreateFrame("Frame", nil, UIParent))
    R.cursor:SetFrameStrata("TOOLTIP")
    R.cursor:SetSize(28, 28)
    R.cursor:EnableMouse(false)
    R.DrawGlyph(R.cursor, 28)
    R.cursor:Hide()

    R.box = own(CreateFrame("Frame", nil, UIParent))
    R.box:SetFrameStrata("TOOLTIP")
    R.box:EnableMouse(false)
    local fill = R.box:CreateTexture(nil, "BACKGROUND")
    fill:SetAllPoints(R.box)
    fill:SetColorTexture(rgba(S.color.pickFill))
    outline(R.box, S.color.rim, 2)
    R.box:Hide()

    R.tag = own(CreateFrame("Frame", nil, UIParent))
    R.tag:SetFrameStrata("TOOLTIP")
    R.tag:EnableMouse(false)
    local bg = R.tag:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(R.tag)
    bg:SetColorTexture(rgba(S.color.well))
    outline(R.tag, S.color.line2, 1)
    R.tagText = R.tag:CreateFontString(nil, "OVERLAY")
    R.tagText:SetFont(S.font.mono, 12, "")
    R.tagText:SetTextColor(rgba(S.color.text))
    R.tagText:SetJustifyH("LEFT")
    R.tagText:SetPoint("TOPLEFT", 6, -6)
    R.tag:Hide()

    -- Catcher: our plain full-screen frame. Takes the click in click mode and
    -- the Escape key in both modes. Never a secure or protected template.
    R.catcher = own(CreateFrame("Frame", nil, UIParent))
    R.catcher:SetFrameStrata("FULLSCREEN_DIALOG")
    R.catcher:SetAllPoints(UIParent)
    R.catcher:EnableKeyboard(true)
    R.catcher:SetScript("OnKeyDown", function(self, key)
        local esc = (key == "ESCAPE")
        pcall(self.SetPropagateKeyboardInput, self, not esc)
        if esc then R.Cancel() end
    end)
    R.catcher:SetScript("OnMouseDown", function(_, button)
        if button == "RightButton" then R.Cancel() else R.Finish() end
    end)
    R.catcher:Hide()
end

local function uiScale() return UIParent:GetEffectiveScale() end

function R.Tick()
    local x, y = GetCursorPosition()
    local s = uiScale()
    R.cursor:ClearAllPoints()
    R.cursor:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x / s, y / s)
    if R.mode == "drag" and not R.moved and R.start then
        if math.abs(x - R.start[1]) + math.abs(y - R.start[2]) > 8 * s then R.moved = true end
    end
    local hits = lib.Probe.HitsAt(R.snap or {}, x, y)
    R.hits = hits
    local top = hits[1]
    if not top then
        R.box:Hide(); R.tag:Hide(); R.top = nil
        return
    end
    R.box:ClearAllPoints()
    R.box:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", top.l / s, top.b / s)
    R.box:SetSize(math.max(2, (top.r - top.l) / s), math.max(2, (top.t - top.b) / s))
    R.box:Show()
    if R.top ~= top.f then
        R.top = top.f
        local P = lib.Probe
        local owner, _, known = P.Owner(top.f)
        if not known then owner = "owner not traced (needs /reload)" end
        R.tagText:SetText(P.Name(top.f) .. "\n" .. owner .. "\n" .. P.round((top.r - top.l) / s, 0) .. " x " .. P.round((top.t - top.b) / s, 0) .. "   Esc cancels")
        R.tag:SetSize(R.tagText:GetStringWidth() + 12, R.tagText:GetStringHeight() + 12)
    end
    R.tag:ClearAllPoints()
    R.tag:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", x / s + 20, y / s - 60)
    R.tag:Show()
end

-- mode: "drag" (mouse held on the reticle) or "click" (next click picks)
function R.Begin(mode)
    ensure()
    if R.ticker then R.ticker:Cancel() end
    R.mode = mode
    R.moved = false
    local x, y = GetCursorPosition()
    R.start = { x, y }
    R.snap = lib.Probe.Snapshot()
    R.catcher:EnableMouse(mode == "click")
    R.catcher:Show()
    R.cursor:Show()
    R.ticker = C_Timer.NewTicker(0.05, R.Tick)
    R.Tick()
end

local function stop()
    if R.ticker then R.ticker:Cancel() R.ticker = nil end
    R.mode = nil
    if R.cursor then R.cursor:Hide(); R.box:Hide(); R.tag:Hide(); R.catcher:Hide() end
    R.snap = nil
end

function R.Finish()
    if not R.mode then return end
    R.Tick()
    local hits = R.hits or {}
    local top = hits[1]
    local stack = {}
    for i = 1, math.min(#hits, 12) do stack[i] = hits[i].f end
    stop()
    R.hits = nil
    if top then lib:Select(top.f, stack) end
end

function R.Cancel()
    stop()
    R.hits = nil
end

-- Mouse handlers for the reticle button beside the title.
function R.OnDown(_, button)
    if button == "LeftButton" and not R.mode then R.Begin("drag") end
end
function R.OnUp(_, button)
    if R.mode ~= "drag" then return end
    if R.moved then
        R.Finish()
    else
        R.mode = "click"   -- a plain click: the next click picks
        R.catcher:EnableMouse(true)
    end
end
