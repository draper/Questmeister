-- Questmeister RouteLayer.lua. The world-map surface for one route.
-- Works with any map frame: stitched art, a resized or moved canvas, a changed scale,
-- or a custom overlay. No named map addon is required.
-- Map show, map change, and a short follow-up each measure art inside the scroll area.
-- Points a little past the shown zone stay drawable. Every redraw reads the live canvas.
local _, QM = ...
local NAV = QM.NAV

local RL = {
    STITCH_MIN = -1,
    STITCH_MAX = 2,
    ART_PX = 64,
    RANK = {
        BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5,
        FULLSCREEN = 6, FULLSCREEN_DIALOG = 7, TOOLTIP = 8,
    },
    visible = true,
    artDirty = true,
}
NAV.RL = RL
QM.RouteLayer = RL

local function get(o, m, ...)
    if o == nil or type(o[m]) ~= "function" then
        return nil
    end
    local ok, a, b, c, d = pcall(o[m], o, ...)
    if not ok then
        return nil
    end
    return a, b, c, d
end

local function order(strata, level)
    return (RL.RANK[strata] or 0) * 100000 + (level or 0)
end

local function rectHolds(rect, p)
    return rect and p and type(p.x) == "number" and type(p.y) == "number"
        and p.x >= rect.l and p.x <= rect.r and p.y >= rect.b and p.y <= rect.t
end

function RL.rect(o, scale)
    local l, b, w, h = get(o, "GetRect")
    if type(l) ~= "number" or type(b) ~= "number" or type(w) ~= "number" or type(h) ~= "number" then
        return nil
    end
    scale = scale or get(o, "GetEffectiveScale") or 1
    if type(scale) ~= "number" or scale == 0 then
        scale = 1
    end
    return { l = l * scale, b = b * scale, r = (l + w) * scale, t = (b + h) * scale }
end

function RL.grid(view)
    local rect = RL.rect(view)
    if not rect then
        return {}
    end
    local pts = {}
    for row = 1, 3 do
        for col = 1, 3 do
            pts[#pts + 1] = {
                x = rect.l + (rect.r - rect.l) * col / 4,
                y = rect.b + (rect.t - rect.b) * row / 4,
            }
        end
    end
    return pts
end

function RL.paintsAt(f, pts)
    if not f or not f.GetRegions then
        return false
    end
    if not pts or #pts == 0 then
        return false
    end
    local regions = { f:GetRegions() }
    for _, region in ipairs(regions) do
        if region and get(region, "GetObjectType") == "Texture" then
            local shown = true
            if region.IsShown then
                shown = region:IsShown() and true or false
            end
            local alpha = get(region, "GetAlpha")
            if type(alpha) ~= "number" then
                alpha = 1
            end
            local w, h = get(region, "GetWidth"), get(region, "GetHeight")
            if shown and alpha > 0.5 and type(w) == "number" and type(h) == "number" and w >= RL.ART_PX and h >= RL.ART_PX then
                local rect = RL.rect(region)
                if rect then
                    for _, p in ipairs(pts) do
                        if rectHolds(rect, p) then
                            return true
                        end
                    end
                end
            end
        end
    end
    return false
end

-- Highest painted frame under the scroll area. skip is our own layer.
function RL.topArt(root, skip, pts)
    if not root then
        return nil
    end
    pts = pts or RL.grid(root)
    if not pts or #pts == 0 then
        return nil
    end
    local best
    local seen = {}
    local queue = { root }
    local head, seenN = 1, 0
    while head <= #queue and seenN < 4000 do
        local f = queue[head]
        head = head + 1
        seenN = seenN + 1
        if f and f ~= skip and not seen[f] then
            seen[f] = true
            local banned = get(f, "IsForbidden")
            local shown = true
            if f.IsShown then
                shown = f:IsShown() and true or false
            end
            if not banned and shown then
                if RL.paintsAt(f, pts) then
                    local strata = get(f, "GetFrameStrata") or "MEDIUM"
                    local level = get(f, "GetFrameLevel") or 0
                    local rank = order(strata, level)
                    if not best or rank > best.order then
                        best = { strata = strata, level = level, order = rank, name = get(f, "GetName") }
                    end
                end
                if f.GetChildren then
                    local kids = { f:GetChildren() }
                    for _, kid in ipairs(kids) do
                        queue[#queue + 1] = kid
                    end
                end
            end
        end
    end
    return best
end

function RL.view(map)
    map = map or RL.map or (NAV.PK and NAV.PK.map and NAV.PK.map())
    if not map then
        return nil
    end
    if map.ScrollContainer then
        return map.ScrollContainer
    end
    return get(get(map, "GetCanvas"), "GetParent")
end

function RL.SetRoute(route)
    RL.route = route
end

function RL.SetVisible(on)
    RL.visible = on and true or false
    local f = RL.frame or (NAV.PK and NAV.PK.frame)
    if f and f.Show and f.Hide then
        if RL.visible then
            f:Show()
        else
            f:Hide()
        end
    end
end

function RL.GetSurface()
    local m = RL.metrics or {}
    return {
        frame = RL.frame or (NAV.PK and NAV.PK.frame),
        canvas = m.canvas,
        w = m.w,
        h = m.h,
        scale = m.scale,
        strata = m.strata,
        level = m.level,
        art = RL.art,
    }
end

local function metricsOf(canvas)
    local w = get(canvas, "GetWidth") or 0
    local h = get(canvas, "GetHeight") or 0
    local scale = get(canvas, "GetEffectiveScale") or 1
    if type(scale) ~= "number" or scale == 0 then
        scale = 1
    end
    return w, h, scale
end

function RL.OnSurfaceChange()
    RL.artDirty = true
    if NAV.PK then
        NAV.PK.artDirty = true
        NAV.PK.layerLevel = nil
        if NAV.PK.Draw and not NAV.PK.drawing then
            NAV.PK.Draw()
        end
    end
end

-- Size and scale hooks are separate. A miss on one does not skip the other.
function RL.Attach(map)
    local W = map or (NAV.PK and NAV.PK.map and NAV.PK.map())
    if not W then
        return
    end
    RL.map = W
    if not RL.hookedSize and hooksecurefunc and type(W.OnSizeChanged) == "function" then
        local ok = pcall(hooksecurefunc, W, "OnSizeChanged", function()
            RL.OnSurfaceChange()
        end)
        if ok then
            RL.hookedSize = true
        end
    end
    if not RL.hookedScale and hooksecurefunc and type(W.OnCanvasScaleChanged) == "function" then
        local ok = pcall(hooksecurefunc, W, "OnCanvasScaleChanged", function()
            RL.OnSurfaceChange()
        end)
        if ok then
            RL.hookedScale = true
        end
    end
end

-- Re-read the canvas every time. A new canvas object is reparented. Width, height,
-- and scale are the live values, never a cached copy from an older size.
function RL.Sync(canvas)
    local PK = NAV.PK
    if not canvas then
        return PK and PK.frame
    end
    local f = (PK and PK.frame) or RL.frame
    if not f then
        f = CreateFrame("Frame", "QuestmeisterPickerLayer", canvas)
        f:SetAllPoints(canvas)
        f:SetScript("OnSizeChanged", function()
            if PK and (PK.cands or (PK.guideLive and PK.guideLive())) then
                PK.Draw()
            end
        end)
        if PK then
            PK.frame = f
        end
        RL.frame = f
    elseif f.GetParent and f:GetParent() ~= canvas then
        f:SetParent(canvas)
        f:ClearAllPoints()
        f:SetAllPoints(canvas)
    end
    RL.frame = f
    local w, h, scale = metricsOf(canvas)
    if f.SetSize and w > 0 and h > 0 then
        f:SetSize(w, h)
    end
    local level = (PK and PK.wantLevel and PK.wantLevel(canvas)) or 2007
    local strata = get(canvas, "GetFrameStrata") or "MEDIUM"
    if (PK and PK.artDirty ~= false) or RL.artDirty ~= false then
        if PK then
            PK.artDirty = false
        end
        RL.artDirty = false
        local root = RL.view()
        RL.art = RL.topArt(root, f)
        if PK then
            PK.art = RL.art
        end
    end
    local art = RL.art or (PK and PK.art)
    if art and order(art.strata, 0) >= order(strata, 0) then
        strata = art.strata
        level = math.max(level, (art.level or 0) + 1)
    end
    local cap = (PK and PK.LEVEL_CAP) or 9900
    if level > cap then
        level = cap
    end
    if get(f, "GetFrameStrata") ~= strata and f.SetFrameStrata then
        pcall(f.SetFrameStrata, f, strata)
    end
    pcall(f.SetFrameLevel, f, level)
    if PK then
        PK.layerLevel = level
    end
    RL.metrics = {
        canvas = canvas, w = w, h = h, scale = scale, strata = strata, level = level,
    }
    return f
end

function RL.RefreshAllData()
    local PK = NAV.PK
    if PK and PK.Draw then
        PK.Draw()
    end
end

function RL.Diagnose()
    local PK = NAV.PK
    local m = RL.metrics or {}
    local parent = RL.frame and get(RL.frame, "GetParent")
    return {
        w = m.w,
        h = m.h,
        scale = m.scale,
        strata = m.strata,
        level = m.level,
        canvas = m.canvas,
        parent = parent,
        art = RL.art,
        stitchMin = RL.STITCH_MIN,
        stitchMax = RL.STITCH_MAX,
        hookedSize = RL.hookedSize and true or false,
        hookedScale = RL.hookedScale and true or false,
        route = RL.route and RL.route.id,
        verdict = PK and PK.verdict and PK.verdict() or nil,
    }
end

RL.MAP_W = 1002
RL.ZOOM_MIN = 0.68
RL.STEP_ZOOM_MIN = 0.74
RL.DOT_RADIUS = 3.6
RL.DOT_RADIUS_MIN = 2.4
RL.DOT_BORDER = 1.5
RL.DOT_BORDER_MIN = 1.2
RL.ACTIVE_PX = 38
RL.STEP_PX = 23
RL.TIP_PX = 1.19
RL.ACTIVE_NUM_Y = 21.4
RL.TEX_ACTIVE_BASE = "Interface\\AddOns\\Questmeister\\media\\pin-active-teardrop-base"
RL.TEX_ACTIVE = "Interface\\AddOns\\Questmeister\\media\\pin-active-teardrop"
RL.TEX_STEP_BASE = "Interface\\AddOns\\Questmeister\\media\\pin-step-circle-base"
RL.TEX_STEP = "Interface\\AddOns\\Questmeister\\media\\pin-step-circle"
RL.DOT_FILL = { 124 / 255, 200 / 255, 255 / 255, 1 }
RL.DOT_EDGE = { 10 / 255, 20 / 255, 36 / 255, 1 }
RL.STATE = {
    pickup = { 0.337, 0.706, 1.000, 1 },
    questing = { 0.647, 0.545, 1.000, 1 },
    turnin = { 0.278, 0.820, 0.549, 1 },
    neutral = { 0.529, 0.800, 1.000, 1 },
}

local function clampN(v, lo, hi)
    if v < lo then
        return lo
    end
    if v > hi then
        return hi
    end
    return v
end

function RL.ZoomK(mapWidth)
    return clampN((mapWidth or 0) / RL.MAP_W, RL.ZOOM_MIN, 1)
end

function RL.StepK(k)
    if k < RL.STEP_ZOOM_MIN then
        return RL.STEP_ZOOM_MIN
    end
    return k
end

function RL.DotRadius(k)
    local r = RL.DOT_RADIUS * k
    if r < RL.DOT_RADIUS_MIN then
        return RL.DOT_RADIUS_MIN
    end
    return r
end

function RL.DotBorder(k)
    local b = RL.DOT_BORDER * k
    if b < RL.DOT_BORDER_MIN then
        return RL.DOT_BORDER_MIN
    end
    return b
end

function RL.StateColor(stage)
    local s = stage and string.lower(tostring(stage)) or ""
    if s == "pickup" or s == "pick up" or s == "accept" then
        return RL.STATE.pickup
    end
    if s == "turnin" or s == "turn in" or s == "complete" or s == "handin" then
        return RL.STATE.turnin
    end
    if s == "questing" or s == "quest" or s == "objective" then
        return RL.STATE.questing
    end
    return RL.STATE.neutral
end

function RL.ActiveAnchor(px, py, k)
    return px / k, -py / k - RL.TIP_PX
end

function RL.StepAnchor(px, py, k)
    return px / k, -py / k
end

function RL.Report()
    local PK = NAV.PK
    if PK and PK.mapReport then
        return PK.mapReport()
    end
    return nil
end
