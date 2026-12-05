-- Questmeister Chrome.lua (0.2.4, Dec 5 2026): shared neon rim and bloom for the
-- route bar, the next-step popup, Three Lanes, and the quest text reader.
-- Same tube art as Traymeister (neon-rim, neon-glow). Glow geometry matches
-- Traymeister.lua: 9-slice l/r/t/b = 32 (1x units), idle outset 24, glow alpha
-- capped at 0.8. States only swap vertex, outset, and show/hide. No OnUpdate.
-- Alpha is set on the fill texture only, never on the whole frame.
local _, QM = ...

local MEDIA = "Interface\\AddOns\\Questmeister\\media\\"

-- Slice sizes and outsets are in 1x UI units, same table as Traymeister.lua.
local SLICES = {
    rim = { file = "neon-rim", texW = 128, texH = 128, refW = 50, refH = 50, l = 16, r = 16, t = 16, b = 16, out = 5 },
    glow = { file = "neon-glow", texW = 256, texH = 256, refW = 80, refH = 80, l = 32, r = 32, t = 32, b = 32, out = 24 },
}

local FILL_RGB = { 16 / 255, 22 / 255, 28 / 255 } -- #10161C
local RIM_RGB = { 135 / 255, 204 / 255, 255 / 255 } -- #87CCFF
local MUTE_TEXT = { 102 / 255, 112 / 255, 123 / 255 } -- #66707B
local GLOW_CAP = 0.8
local SHORT_H = 40

-- Idle outset 24, then hover +2 and selected +4, as a stack on the tray glow.
-- Vertex alpha is always capped at GLOW_CAP.
local STATES = {
    idle = { outset = 24, rgb = { 0.53, 0.80, 1.00 }, a = 0.80, glow = true, ring = false, accent = false, rimA = 1 },
    hover = { outset = 26, rgb = { 0.62, 0.88, 1.00 }, a = 0.80, glow = true, ring = false, accent = false, rimA = 1 },
    selected = { outset = 28, rgb = { 0.70, 0.92, 1.00 }, a = 0.80, glow = true, ring = true, accent = true, rimA = 1 },
    disabled = { outset = 24, rgb = { 0.53, 0.80, 1.00 }, a = 0.80, glow = false, ring = false, accent = false, rimA = 0.40 },
}

local function sidePoint(fromRight, fromBottom)
    return (fromBottom and "BOTTOM" or "TOP") .. (fromRight and "RIGHT" or "LEFT")
end

local function capA(a)
    a = tonumber(a) or 0
    if a > GLOW_CAP then
        return GLOW_CAP
    end
    if a < 0 then
        return 0
    end
    return a
end

local function scaledOutset(base, height)
    if type(height) == "number" and height > 0 and height < SHORT_H then
        return math.floor(base * height / SHORT_H + 0.5)
    end
    return base
end

local function placeNine(parts, spec, outset)
    local o, s = outset, 2
    local xe = { { false, -o }, { false, spec.l - o }, { true, o - spec.r }, { true, o } }
    local ye = { { false, o }, { false, o - spec.t }, { true, spec.b - o }, { true, -o } }
    local n = 0
    for row = 1, 3 do
        for col = 1, 3 do
            if spec.center or row ~= 2 or col ~= 2 then
                n = n + 1
                local tx = parts[n]
                if tx then
                    local x0, x1, y0, y1 = xe[col], xe[col + 1], ye[row], ye[row + 1]
                    tx:ClearAllPoints()
                    tx:SetPoint("TOPLEFT", tx:GetParent(), sidePoint(x0[1], y0[1]), x0[2], y0[2])
                    tx:SetPoint("BOTTOMRIGHT", tx:GetParent(), sidePoint(x1[1], y1[1]), x1[2], y1[2])
                end
            end
        end
    end
end

local function tintNine(parts, r, g, b, a)
    for i = 1, #parts do
        parts[i]:SetVertexColor(r, g, b, a)
    end
end

local function showNine(parts, on)
    for i = 1, #parts do
        if on then
            parts[i]:Show()
        else
            parts[i]:Hide()
        end
    end
end

local function makeNine(owner, spec, layer, sub, blend)
    local s = 2
    local W, H = spec.texW, spec.texH
    local rw, rh = spec.refW * s, spec.refH * s
    local u = { 0, spec.l * s / W, (rw - spec.r * s) / W, rw / W }
    local v = { 0, spec.t * s / H, (rh - spec.b * s) / H, rh / H }
    local parts = {}
    for row = 1, 3 do
        for col = 1, 3 do
            if spec.center or row ~= 2 or col ~= 2 then
                local tx = owner:CreateTexture(nil, layer, nil, sub)
                tx:SetTexture(MEDIA .. spec.file)
                tx:SetTexCoord(u[col], u[col + 1], v[row], v[row + 1])
                if blend and tx.SetBlendMode then
                    pcall(tx.SetBlendMode, tx, blend)
                end
                parts[#parts + 1] = tx
            end
        end
    end
    placeNine(parts, spec, spec.out)
    return parts
end

local function frameHeight(f)
    if f and f.GetHeight then
        local h = f:GetHeight()
        if type(h) == "number" then
            return h
        end
    end
    return 0
end

local function applyState(neo, stateName, height)
    local st = STATES[stateName] or STATES.idle
    local outset = scaledOutset(st.outset, height)
    local a = capA(st.a)
    neo.state = stateName
    neo.outset = outset
    neo.vertex = { st.rgb[1], st.rgb[2], st.rgb[3], a }
    neo.glowShown = st.glow and true or false
    neo.rimA = st.rimA
    tintNine(neo.glow, st.rgb[1], st.rgb[2], st.rgb[3], a)
    placeNine(neo.glow, SLICES.glow, outset)
    showNine(neo.glow, st.glow)
    tintNine(neo.rim, RIM_RGB[1], RIM_RGB[2], RIM_RGB[3], st.rimA)
    if neo.ring then
        if st.ring then
            neo.ring:Show()
        else
            neo.ring:Hide()
        end
    end
    if neo.accent then
        if st.accent then
            neo.accent:Show()
        else
            neo.accent:Hide()
        end
    end
end

local function setFill(neo, mode)
    mode = (mode == "light") and "light" or "solid"
    local a = (mode == "light") and 0.73 or 1
    neo.fillMode = mode
    neo.fillAlpha = a
    if neo.fill then
        neo.fill:SetVertexColor(FILL_RGB[1], FILL_RGB[2], FILL_RGB[3], a)
        -- never SetAlpha on the parent frame
        if neo.fill.SetAlpha then
            -- colour already carries alpha; leave texture alpha at 1
            pcall(neo.fill.SetAlpha, neo.fill, 1)
        end
    end
end

-- ApplyNeonChrome(frame, opts)
-- opts.fill   "light" (route bar, fill alpha 0.73) or "solid" (popup, Three Lanes default)
-- opts.state  idle | hover | selected | disabled
-- opts.shadow optional font strings to give a dark text shadow (route bar)
function QM.ApplyNeonChrome(frame, opts)
    if not frame then
        return nil
    end
    opts = opts or {}
    local neo = frame._neon
    if not neo then
        neo = { paths = {} }
        -- Glow first (under the well), then fill, then rim. Inner ring and left accent on top.
        neo.glow = makeNine(frame, SLICES.glow, "BACKGROUND", -8, "ADD")
        neo.fill = frame:CreateTexture(nil, "BACKGROUND", nil, 0)
        neo.fill:SetTexture(MEDIA .. "fill")
        neo.fill:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
        neo.fill:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
        neo.rim = makeNine(frame, SLICES.rim, "BORDER", 0, "BLEND")
        -- 1 px #87CCFF inner ring (four edges), shown only when selected.
        local ring = frame:CreateTexture(nil, "BORDER", nil, 1)
        -- A single 1 px inset is four thin textures parented as a group on a table.
        neo.ringParts = {}
        local function edge(w, h, p1, rel1, x1, y1, p2, rel2, x2, y2)
            local tx = frame:CreateTexture(nil, "BORDER", nil, 1)
            tx:SetColorTexture(RIM_RGB[1], RIM_RGB[2], RIM_RGB[3], 1)
            if w then
                tx:SetWidth(w)
            end
            if h then
                tx:SetHeight(h)
            end
            tx:SetPoint(p1, frame, rel1, x1, y1)
            if p2 then
                tx:SetPoint(p2, frame, rel2, x2, y2)
            end
            tx:Hide()
            neo.ringParts[#neo.ringParts + 1] = tx
            return tx
        end
        edge(nil, 1, "TOPLEFT", "TOPLEFT", 2, -2, "TOPRIGHT", "TOPRIGHT", -2, -2)
        edge(nil, 1, "BOTTOMLEFT", "BOTTOMLEFT", 2, 2, "BOTTOMRIGHT", "BOTTOMRIGHT", -2, 2)
        edge(1, nil, "TOPLEFT", "TOPLEFT", 2, -2, "BOTTOMLEFT", "BOTTOMLEFT", 2, 2)
        edge(1, nil, "TOPRIGHT", "TOPRIGHT", -2, -2, "BOTTOMRIGHT", "BOTTOMRIGHT", -2, 2)
        neo.ring = {
            Show = function()
                showNine(neo.ringParts, true)
            end,
            Hide = function()
                showNine(neo.ringParts, false)
            end,
        }
        local acc = frame:CreateTexture(nil, "BORDER", nil, 2)
        acc:SetWidth(3)
        acc:SetColorTexture(RIM_RGB[1], RIM_RGB[2], RIM_RGB[3], 1)
        acc:SetPoint("TOPLEFT", frame, "TOPLEFT", 2, -2)
        acc:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 2, 2)
        acc:Hide()
        neo.accent = acc
        neo.paths = {
            rim = MEDIA .. "neon-rim",
            glow = MEDIA .. "neon-glow",
            fill = MEDIA .. "fill",
            wash = MEDIA .. "wash",
            inset = MEDIA .. "inset",
            underline = MEDIA .. "underline",
            track = MEDIA .. "scroll-track",
            thumb = MEDIA .. "scroll-thumb",
            thumbHot = MEDIA .. "scroll-thumb-hot",
        }
        frame._neon = neo
    end
    if opts.shadow then
        local list = opts.shadow
        for i = 1, #list do
            local fs = list[i]
            if fs and fs.SetShadowColor then
                pcall(fs.SetShadowColor, fs, 0, 0, 0, 0.85)
                pcall(fs.SetShadowOffset, fs, 1, -1)
            end
        end
    end
    setFill(neo, opts.fill or neo.fillMode or "solid")
    applyState(neo, opts.state or "idle", opts.height or frameHeight(frame))
    return neo
end

function QM.SetNeonState(frame, state, height)
    local neo = frame and frame._neon
    if not neo then
        return nil
    end
    applyState(neo, state, height or frameHeight(frame))
    return neo
end

function QM.SetNeonFill(frame, mode)
    local neo = frame and frame._neon
    if not neo then
        return nil
    end
    setFill(neo, mode)
    return neo
end

function QM.NeonInfo(frame)
    return frame and frame._neon or nil
end

function QM.NeonStates()
    return STATES
end

function QM.NeonMediaRoot()
    return MEDIA
end

function QM.NeonGlowCap()
    return GLOW_CAP
end

function QM.NeonScaledOutset(base, height)
    return scaledOutset(base, height)
end

function QM.NeonMuteText()
    return MUTE_TEXT
end

QM.NEON_MEDIA = MEDIA
