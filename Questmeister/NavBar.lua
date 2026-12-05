-- Questmeister NavBar.lua (0.2.5.7, Dec 5 2026): the active route bar, neon chrome.
local _, QM = ...
local NAV = QM.NAV

-- A flat bar, direction B (#0B0F14, a 1 px border, a teal accent edge). Where it sits is the
-- setting navBarAt (Dec 5 2026, Ed: "closer to the plugin - not at the top of the screen"):
--   panel   (default) flush under the Questmeister panel when it is shown, same width, a 4 px
--           gap; directly above it when below would leave the screen; under the Minimap cluster
--           (right-aligned) when the panel is hidden.
--   minimap always under the Minimap cluster.
--   top     the old spot, top-center, 32 px down.
-- A three-dot glyph, the route number, the target, distance and compass, where the spot came
-- from, and a dotted progress track along the bottom edge. Its X only hides the bar; the route
-- keeps going (/questmeister nav stop, or a new pick, ends it).
-- No OnUpdate: the bar re-anchors from the panel's OnShow, OnHide and OnDragStop hooks (HookScript),
-- the world map's OnShow and OnHide, and on every NAV.Bar.Update.
local B = { dots = {} }
NAV.Bar = B
B.W, B.H, B.TOP = 380, 36, -32
B.GAP = 4
B.PAD = 5          -- clear space above and below the 14 px type, inside the rim
B.RIM_IN = 5       -- neon rim occupies this many px inward from the frame edge
B.TITLE_SIZE = 14
B.TAG_SIZE = 10
B.TOGGLE_W = 22
B.MODES = { panel = true, minimap = true, top = true }
B.BACK = { 0.043, 0.059, 0.078, 0.97 }      -- #0B0F14
B.EDGE = { 0.17, 0.24, 0.29, 1 }
B.TEAL = { 0.30, 0.85, 0.90, 1 }
B.placed = {}
B.TRACK_STEP, B.TRACK_DOT = 7, 3
B.FONT = "Fonts\\ARIALN.TTF"
B.OFF = { 0.18, 0.21, 0.26 }

local function font(fs, size, flags)
    if not pcall(fs.SetFont, fs, B.FONT, size, flags or "") then
        fs:SetFontObject(GameFontHighlightSmall)
    end
    return fs
end

-- The progress track: as many dots as fit the bar's width (more are made when the bar widens).
function B.layout(width)
    local f = B.frame
    local n = math.max(1, math.floor((width or B.W) / B.TRACK_STEP) - 1)
    for i = #B.dots + 1, n do
        local d = f:CreateTexture(nil, "ARTWORK")
        d:SetSize(B.TRACK_DOT, 2)
        d:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", (i - 1) * B.TRACK_STEP + 4, B.RIM_IN + 1)
        B.dots[i] = d
    end
    for i, d in ipairs(B.dots) do
        if i <= n then
            d:Show()
        else
            d:Hide()
        end
    end
    B.nDots = n
end

function B.ensure()
    if B.frame then
        return B.frame
    end
    local f = CreateFrame("Frame", "QuestmeisterNavBar", UIParent)
    f:SetSize(B.W, B.H)
    f:SetPoint("TOP", UIParent, "TOP", 0, B.TOP)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f.edge = f:CreateTexture(nil, "BACKGROUND", nil, 0)
    f.edge:SetAllPoints(f)
    f.edge:SetColorTexture(B.EDGE[1], B.EDGE[2], B.EDGE[3], B.EDGE[4])      -- the 1 px border shows around the inset back
    f.back = f:CreateTexture(nil, "BACKGROUND", nil, 1)
    f.back:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    f.back:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
    f.back:SetColorTexture(B.BACK[1], B.BACK[2], B.BACK[3], B.BACK[4])
    f.accent = f:CreateTexture(nil, "BORDER")
    f.accent:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    f.accent:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 1, 1)
    f.accent:SetWidth(2)
    f.accent:SetColorTexture(B.TEAL[1], B.TEAL[2], B.TEAL[3], 1)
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
            GameTooltip:SetText("Hide this bar. The route keeps going; /questmeister nav stop ends it.", 1, 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    f.close:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    f.tag = font(f:CreateFontString(nil, "OVERLAY"), B.TAG_SIZE)
    f.tag:SetPoint("RIGHT", f.close, "LEFT", -6, 0)
    f.tag:SetTextColor(0.5, 0.55, 0.63)
    if f.tag.SetJustifyV then
        f.tag:SetJustifyV("MIDDLE")
    end
    f.dist = font(f:CreateFontString(nil, "OVERLAY"), B.TITLE_SIZE)
    f.dist:SetPoint("RIGHT", f.tag, "LEFT", -8, 0)
    f.dist:SetTextColor(1, 1, 1)
    if f.dist.SetJustifyV then
        f.dist:SetJustifyV("MIDDLE")
    end
    f.title = font(f:CreateFontString(nil, "OVERLAY"), B.TITLE_SIZE)
    f.title:SetPoint("LEFT", f.badgeEdge, "RIGHT", 6, 0)
    f.title:SetPoint("RIGHT", f.dist, "LEFT", -8, 0)
    f.title:SetJustifyH("LEFT")
    if f.title.SetJustifyV then
        f.title:SetJustifyV("MIDDLE")
    end
    if f.title.SetWordWrap then
        f.title:SetWordWrap(false)
    end
    f.title:SetTextColor(1, 1, 1)
    local tog = CreateFrame("Button", "QuestmeisterListToggle", f)
    tog:SetSize(B.TOGGLE_W, B.TOGGLE_W)
    tog:SetPoint("RIGHT", f.close, "LEFT", -4, 0)
    tog.bg = tog:CreateTexture(nil, "BACKGROUND")
    tog.bg:SetAllPoints(tog)
    tog.bg:SetColorTexture(16 / 255, 22 / 255, 28 / 255, 0.92)
    tog.edge = tog:CreateTexture(nil, "BORDER")
    tog.edge:SetAllPoints(tog)
    tog.edge:SetColorTexture(0.529, 0.800, 1.0, 1)
    tog.inner = tog:CreateTexture(nil, "ARTWORK")
    tog.inner:SetPoint("TOPLEFT", tog, "TOPLEFT", 1, -1)
    tog.inner:SetPoint("BOTTOMRIGHT", tog, "BOTTOMRIGHT", -1, 1)
    tog.inner:SetColorTexture(16 / 255, 22 / 255, 28 / 255, 0.92)
    tog.t = font(tog:CreateFontString(nil, "OVERLAY"), 11)
    tog.t:SetPoint("CENTER", tog, "CENTER", 0, 0)
    tog.t:SetText("Q")
    tog.t:SetTextColor(0.84, 0.90, 0.96)
    tog:SetScript("OnClick", function()
        if Questmeister and Questmeister.ToggleMain then
            Questmeister.ToggleMain()
        elseif NAV.TL and NAV.TL.toggle then
            NAV.TL.toggle()
        end
        B.syncToggle()
    end)
    tog:SetScript("OnEnter", function(self)
        if GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            local open = NAV.TL and NAV.TL.shown and NAV.TL.shown()
            GameTooltip:SetText(open and "Hide the quest list" or "Show the quest list", 1, 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    tog:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    f.toggle = tog
    f.tag:ClearAllPoints()
    f.tag:SetPoint("RIGHT", tog, "LEFT", -6, 0)
    B.frame = f
    B.layout(B.W)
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
        QM.ApplyNeonChrome(f, {
            fill = "light",
            state = "idle",
            shadow = { f.title, f.dist, f.tag, f.num, f.close and f.close.t },
        })
    end
    f:SetScript("OnEnter", function(self)
        if QM.SetNeonState then
            QM.SetNeonState(self, "hover")
        end
        if GameTooltip and B.tip then
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:SetText(B.tip, 1, 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    f:SetScript("OnLeave", function(self)
        if QM.SetNeonState then
            QM.SetNeonState(self, "idle")
        end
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
    local lit = math.floor(p * (B.nDots or #B.dots) + 0.5)
    for i, d in ipairs(B.dots) do
        if i <= lit then
            d:SetColorTexture(c[1], c[2], c[3], 1)
        else
            d:SetColorTexture(B.OFF[1], B.OFF[2], B.OFF[3], 1)
        end
    end
    B.tip = info.tip
    B.last = info
    f.title:SetTextColor(1, 1, 1)
    B.hookPanels()
    B.anchor()
    B.syncToggle()
    f:Show()
    if NAV.TL and NAV.TL.applyFoot then
        NAV.TL.applyFoot()
    end
end

-- ------------------------------------------------------------------ where it sits
function B.mode()
    local v = QM.db and QM.db().settings and QM.db().settings.navBarAt
    return B.MODES[v] and v or "panel"
end

-- The Questmeister panel the bar sits under: the Three Lanes frame, or the quest log frame.
function B.panel()
    local list = { NAV.TL and NAV.TL.frame, rawget(_G, "QuestmeisterQuestLogFrame") }
    for i = 1, 2 do
        local p = list[i]
        if p and p:IsShown() then
            return p
        end
    end
    return nil
end

local function worldMapOpen()
    local w = rawget(_G, "WorldMapFrame")
    return w and w.IsShown and w:IsShown() and true or false
end

-- Panel strata (DIALOG); above the world map (FULLSCREEN_DIALOG) while the map is open.
function B.strata()
    return worldMapOpen() and "FULLSCREEN_DIALOG" or "DIALOG"
end

-- Place the bar. rel is the frame it hangs from; below it with the gap, or above it when below would
-- pass the bottom edge of the screen. Clamped to the screen by the frame itself.
local function hang(f, rel, rightAligned, width)
    local k = ((rel.GetEffectiveScale and rel:GetEffectiveScale()) or 1) / ((f.GetEffectiveScale and f:GetEffectiveScale()) or 1)
    local bottom = rel.GetBottom and rel:GetBottom()
    local floorY = B.actionTop()
    local flip = bottom ~= nil and (bottom * k - B.GAP - B.H) < floorY
    f:ClearAllPoints()
    local me = rightAligned and "RIGHT" or "LEFT"
    if flip then
        -- Bottom of the bar is fixed; extra height grows upward.
        f:SetPoint("BOTTOM" .. me, rel, "TOP" .. me, 0, B.GAP)
    else
        f:SetPoint("TOP" .. me, rel, "BOTTOM" .. me, 0, -B.GAP)
    end
    return flip and "above" or "below"
end

-- Top of the default action bars, or a modest lift if that frame is absent.
function B.actionTop()
    local mb = rawget(_G, "MainMenuBar")
    if not mb then
        return 0
    end
    if mb.IsShown and mb:IsShown() and mb.GetTop then
        local top = mb:GetTop()
        if type(top) == "number" and top > 0 then
            return top
        end
    end
    return 80
end

function B.anchor()
    local f = B.frame
    if not f then
        return
    end
    local mode = B.mode()
    local panel = (mode == "panel") and B.panel() or nil
    local cluster = rawget(_G, "MinimapCluster") or rawget(_G, "Minimap")
    local width, where, side = B.W, "top", nil
    f:SetFrameStrata(B.strata())
    if panel then
        width = math.max(120, (panel:GetWidth() or B.W) * (((panel.GetEffectiveScale and panel:GetEffectiveScale()) or 1) / ((f.GetEffectiveScale and f:GetEffectiveScale()) or 1)))
        f:SetWidth(width)
        side = hang(f, panel, false)
        where = "panel"
    elseif mode == "minimap" and cluster then
        f:SetWidth(width)
        local star = NAV.LS and NAV.LS.frame
        if star and star.IsShown and star:IsShown() then
            side = hang(f, star, true)
            where = "lodestar"
        else
            side = hang(f, cluster, true)
            where = "minimap"
        end
    elseif mode ~= "top" then
        -- Main list is hidden (or not yet made): keep the bar as the always-on
        -- control, just above the action bars. Extra height grows upward.
        f:SetWidth(width)
        local lift = B.actionTop() + B.GAP
        f:ClearAllPoints()
        f:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, lift)
        side = "up"
        where = "bottom"
    else
        f:SetWidth(width)
        f:ClearAllPoints()
        f:SetPoint("TOP", UIParent, "TOP", 0, B.TOP)
        side = "top"
    end
    B.layout(width)
    B.placed = { mode = mode, where = where, side = side, width = width, strata = B.strata() }
end

-- Re-anchor from the panel's own show, hide and drag-stop, and from the world map's show and hide.
-- HookScript only: the frames' own scripts stay as they are. Called again whenever the frames may
-- have been made since (each Update).
local function hookOnce(frame, key, scripts)
    if not (frame and frame.HookScript) then
        return
    end
    B.hooked = B.hooked or {}
    if B.hooked[frame] then
        return
    end
    B.hooked[frame] = true
    for _, what in ipairs(scripts) do
        pcall(frame.HookScript, frame, what, function()
            if B.frame and B.frame:IsShown() then
                B.anchor()
            end
        end)
    end
end

function B.hookPanels()
    hookOnce(NAV.TL and NAV.TL.frame, "lanes", { "OnShow", "OnHide", "OnDragStop" })
    hookOnce(rawget(_G, "QuestmeisterQuestLogFrame"), "log", { "OnShow", "OnHide", "OnDragStop" })
    hookOnce(rawget(_G, "WorldMapFrame"), "map", { "OnShow", "OnHide" })
end

function B.setMode(mode)
    if not B.MODES[mode] then
        return false
    end
    QM.db().settings.navBarAt = mode
    B.hookPanels()
    B.anchor()
    return true
end

function B.syncToggle()
    local f = B.frame
    if not (f and f.toggle and f.toggle.t) then
        return
    end
    local open = NAV.TL and NAV.TL.shown and NAV.TL.shown()
    f.toggle.t:SetText("Q")
    local a = open and 1 or 0.7
    if f.toggle.edge and f.toggle.edge.SetVertexColor then
        f.toggle.edge:SetVertexColor(0.529, 0.800, 1.0, a)
    end
    if f.toggle.t.SetTextColor then
        f.toggle.t:SetTextColor(open and 1 or 0.84, open and 1 or 0.90, open and 1 or 0.96)
    end
end

-- Clear the route text but keep the bar up so the list toggle stays on screen.
function B.idle()
    local f = B.ensure()
    B.tip = nil
    B.last = nil
    f.num:SetText("")
    f.title:SetText("No route")
    f.dist:SetText("")
    f.tag:SetText("")
    if f.num.SetTextColor then
        f.title:SetTextColor(0.62, 0.70, 0.76)
    end
    for _, d in ipairs(B.dots) do
        d:SetColorTexture(B.OFF[1], B.OFF[2], B.OFF[3], 1)
    end
    B.syncToggle()
    B.anchor()
    f:Show()
    if NAV.TL and NAV.TL.applyFoot then
        NAV.TL.applyFoot()
    end
    return f
end

function B.Hide()
    B.idle()
end
