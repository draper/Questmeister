-- Questmeister Chrome.lua (0.2.5.4, Dec 5 2026): shared neon rim and bloom for the
-- route bar, the next-step popup, Three Lanes, Lodestar, and the quest text reader.
-- Light fill may add a denser top band (0.92) that fades to the 0.73 body over 16 px.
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

local HEADER_A = 0.92
local LIGHT_A = 0.73
local FADE_H = 16

local function colourFill(tx, a)
    if not tx then
        return
    end
    tx:SetVertexColor(FILL_RGB[1], FILL_RGB[2], FILL_RGB[3], a)
    -- never SetAlpha on the parent frame; texture alpha stays 1, colour carries the value
    if tx.SetAlpha then
        pcall(tx.SetAlpha, tx, 1)
    end
end

local function placeBodyFill(neo)
    local f, fill = neo.frame, neo.fill
    if not (f and fill and fill.ClearAllPoints) then
        return
    end
    fill:ClearAllPoints()
    if neo.fillMode == "light" and neo.headerH then
        local top = -(neo.headerH + (neo.fadeH or FADE_H))
        fill:SetPoint("TOPLEFT", f, "TOPLEFT", 0, top)
        fill:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    else
        fill:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
        fill:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    end
end

local function showTex(tx, on)
    if not tx then
        return
    end
    if on then
        tx:Show()
    else
        tx:Hide()
    end
end

local function syncHeader(neo)
    if not neo or not neo.headerH then
        return
    end
    local light = neo.fillMode == "light"
    if not light then
        showTex(neo.headerFill, false)
        showTex(neo.headerFade, false)
        showTex(neo.headerFadeA, false)
        showTex(neo.headerFadeB, false)
        placeBodyFill(neo)
        return
    end
    showTex(neo.headerFill, true)
    if neo.fadeByGradient then
        showTex(neo.headerFade, true)
        showTex(neo.headerFadeA, false)
        showTex(neo.headerFadeB, false)
    else
        showTex(neo.headerFade, false)
        showTex(neo.headerFadeA, true)
        showTex(neo.headerFadeB, true)
    end
    placeBodyFill(neo)
end

local function setFill(neo, mode)
    mode = (mode == "light") and "light" or "solid"
    local a = (mode == "light") and LIGHT_A or 1
    neo.fillMode = mode
    neo.fillAlpha = a
    if neo.fill then
        colourFill(neo.fill, a)
    end
    syncHeader(neo)
end

local function paintFade(tx, topA, botA)
    local r, g, b = FILL_RGB[1], FILL_RGB[2], FILL_RGB[3]
    if not tx then
        return false
    end
    -- VERTICAL: first colour is the bottom, second is the top.
    if tx.SetGradientAlpha then
        local ok = pcall(tx.SetGradientAlpha, tx, "VERTICAL", r, g, b, botA, r, g, b, topA)
        if ok then
            return true
        end
    end
    if tx.SetGradient then
        local bot, top
        if CreateColor then
            bot = CreateColor(r, g, b, botA)
            top = CreateColor(r, g, b, topA)
        end
        if bot and top then
            local ok = pcall(tx.SetGradient, tx, "VERTICAL", bot, top)
            if ok then
                return true
            end
        end
    end
    return false
end

local function makeBandTex(frame, sub)
    local tx = frame:CreateTexture(nil, "BACKGROUND", nil, sub or 1)
    if tx.SetColorTexture then
        tx:SetColorTexture(1, 1, 1, 1)
    else
        tx:SetTexture(MEDIA .. "fill")
    end
    return tx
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
        neo.frame = frame
    end
    neo.frame = neo.frame or frame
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

-- ApplyNeonHeaderBand(frame, headerH)
-- Solid 0.92 fill for headerH pixels at the top, then a 16 px fade to the 0.73 body.
-- Only shown when the wrap uses light fill. Sits on BACKGROUND sublevel 1, above the
-- body fill and under child hover wash / selected accent, inside the rim. Never
-- SetAlpha on the frame.
function QM.ApplyNeonHeaderBand(frame, headerH)
    if not frame then
        return nil
    end
    headerH = tonumber(headerH) or 0
    if headerH < 1 then
        return nil
    end
    local neo = frame._neon
    if not neo then
        neo = QM.ApplyNeonChrome(frame, { fill = "light", state = "idle" })
    end
    if not neo then
        return nil
    end
    neo.frame = neo.frame or frame
    neo.headerH = headerH
    neo.fadeH = FADE_H
    neo.headerAlpha = HEADER_A
    if not neo.headerFill then
        -- sublevel 1: above the body fill (0), under the rim (BORDER)
        neo.headerFill = makeBandTex(frame, 1)
        neo.headerFade = makeBandTex(frame, 1)
        neo.headerFadeA = makeBandTex(frame, 1)
        neo.headerFadeB = makeBandTex(frame, 1)
    end
    neo.headerFill:ClearAllPoints()
    neo.headerFill:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    neo.headerFill:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
    neo.headerFill:SetHeight(headerH)
    colourFill(neo.headerFill, HEADER_A)

    neo.headerFade:ClearAllPoints()
    neo.headerFade:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -headerH)
    neo.headerFade:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, -headerH)
    neo.headerFade:SetHeight(FADE_H)
    colourFill(neo.headerFade, (HEADER_A + LIGHT_A) * 0.5)
    local faded = paintFade(neo.headerFade, HEADER_A, LIGHT_A)
    neo.fadeByGradient = faded and true or false
    if not faded then
        local half = FADE_H / 2
        neo.headerFadeA:ClearAllPoints()
        neo.headerFadeA:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -headerH)
        neo.headerFadeA:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, -headerH)
        neo.headerFadeA:SetHeight(half)
        colourFill(neo.headerFadeA, HEADER_A * (2 / 3) + LIGHT_A * (1 / 3))
        neo.headerFadeB:ClearAllPoints()
        neo.headerFadeB:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -(headerH + half))
        neo.headerFadeB:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, -(headerH + half))
        neo.headerFadeB:SetHeight(half)
        colourFill(neo.headerFadeB, HEADER_A * (1 / 3) + LIGHT_A * (2 / 3))
    end
    syncHeader(neo)
    return neo
end

function QM.NeonHeaderAlpha()
    return HEADER_A
end

function QM.NeonLightFillAlpha()
    return LIGHT_A
end

function QM.NeonHeaderFadeH()
    return FADE_H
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

-- Drag a frame for this session only. A /reload or relog restores the default
-- anchor. Combat blocks the move. The client layout cache is not used, and no
-- saved vars are written. grip is the mouse target; host is the frame that
-- moves (defaults to grip).
function QM.allowSessionDrag(grip, host)
    if not grip then
        return
    end
    host = host or grip
    if host.SetMovable then
        host:SetMovable(true)
    end
    if host.SetClampedToScreen then
        host:SetClampedToScreen(true)
    end
    if host.SetDontSavePosition then
        pcall(host.SetDontSavePosition, host, true)
    end
    if host.SetUserPlaced then
        pcall(host.SetUserPlaced, host, false)
    end
    if grip.EnableMouse then
        grip:EnableMouse(true)
    end
    if grip.RegisterForDrag then
        grip:RegisterForDrag("LeftButton")
    end
    grip:SetScript("OnDragStart", function()
        if InCombatLockdown and InCombatLockdown() then
            return
        end
        if host.StartMoving then
            host:StartMoving()
        end
    end)
    grip:SetScript("OnDragStop", function()
        if host.StopMovingOrSizing then
            host:StopMovingOrSizing()
        end
        if host.SetUserPlaced then
            pcall(host.SetUserPlaced, host, false)
        end
        if host.SetDontSavePosition then
            pcall(host.SetDontSavePosition, host, true)
        end
        host._stayPut = true
    end)
end

-- ---------------------------------------------------------------- suppress (0.2.6.1)
-- Right-click a quest row (Three Lanes, Lodestar, the pick list) for a small menu:
-- Suppress takes the quest out of Pick Up, Questing and Lodestar for this character,
-- across sessions. The Rescan button on Three Lanes is the only way back. The menu is
-- the stock dropdown, and it never opens in combat.
local suppressMenu, suppressTarget

-- Repaint every list that can show a quest. The lists filter in the data layer
-- before any row is laid out, so the pooled rows are simply reused.
function QM.SuppressRefresh()
    local api = rawget(_G, "Questmeister")
    if api and api.RefreshQuestLog then
        pcall(api.RefreshQuestLog)
    end
    if api and api.RefreshQuestPickList then
        pcall(api.RefreshQuestPickList)
    end
    local LS = QM.LS
    if LS and LS.rebuild then
        pcall(LS.rebuild)
    end
    local T = QM.NAV and QM.NAV.TL
    if T and T.paintRescan then
        pcall(T.paintRescan)
    end
end

function QM.SuppressQuest(qid, title)
    if not (QM.SUPPRESS and QM.SUPPRESS.add(qid, title)) then
        return false
    end
    print("|cff88ccffQuestmeister|r " .. tostring(title or ("Quest " .. tostring(qid))) ..
        " is suppressed. Rescan on Three Lanes brings it back.")
    QM.SuppressRefresh()
    return true
end

-- The Rescan button: every suppressed quest for this character comes back.
function QM.RescanSuppressed()
    local n = QM.SUPPRESS and QM.SUPPRESS.clear() or 0
    if n > 0 then
        print("|cff88ccffQuestmeister|r Rescan: " .. tostring(n) .. " suppressed quest" ..
            (n == 1 and " is" or "s are") .. " back in your lists.")
    else
        print("|cff88ccffQuestmeister|r Rescan: nothing was suppressed.")
    end
    QM.SuppressRefresh()
    return n
end

local function suppressMenuInit(_, level)
    local t = suppressTarget
    if not t then
        return
    end
    local function info()
        local i = UIDropDownMenu_CreateInfo and UIDropDownMenu_CreateInfo() or {}
        i.notCheckable = true
        return i
    end
    local head = info()
    head.isTitle = true
    head.text = tostring(t.title or ("Quest " .. tostring(t.qid)))
    UIDropDownMenu_AddButton(head, level)
    local sup = info()
    sup.text = "Suppress"
    sup.func = function()
        QM.SuppressQuest(t.qid, t.title)
    end
    UIDropDownMenu_AddButton(sup, level)
    local NAV = QM.NAV
    if NAV and NAV.sel and NAV.sel[t.qid] and NAV.OnRowClick then
        local rm = info()
        rm.text = "Remove from trip"
        rm.func = function()
            pcall(NAV.OnRowClick, { questRow = t.row }, "RightButton")
        end
        UIDropDownMenu_AddButton(rm, level)
    end
    local cancel = info()
    cancel.text = "Cancel"
    cancel.func = function()
        if CloseDropDownMenus then
            CloseDropDownMenus()
        end
    end
    UIDropDownMenu_AddButton(cancel, level)
end

-- rec: any row with questID (or id) and title (or name). Returns true when the menu opened.
function QM.OpenSuppressMenu(rec)
    if InCombatLockdown and InCombatLockdown() then
        return false
    end
    if type(rec) ~= "table" then
        return false
    end
    local qid = tonumber(rec.questID or rec.id)
    if not qid then
        return false
    end
    if not (UIDropDownMenu_Initialize and UIDropDownMenu_AddButton and ToggleDropDownMenu) then
        return false
    end
    suppressTarget = { qid = qid, title = rec.title or rec.name, row = rec }
    if not suppressMenu then
        suppressMenu = CreateFrame("Frame", "QuestmeisterSuppressMenu", UIParent, "UIDropDownMenuTemplate")
    end
    UIDropDownMenu_Initialize(suppressMenu, suppressMenuInit, "MENU")
    ToggleDropDownMenu(1, nil, suppressMenu, "cursor", 0, 0)
    return true
end
