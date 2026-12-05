-- Questmeister Lodestar.lua (0.2.5.4): the minimized Pick Up / Questing / Turn In
-- flow, as a stack under the minimap. One row per tracked quest, each with a
-- lane-coloured glyph, a live arrow and yards. A click opens Three Lanes beside
-- this panel and starts the route through the existing Lanes select; this file
-- owns no routing of its own. Escape or the Three Lanes X closes that pane
-- only: the stack stays on the chosen quest and the route keeps running.
--
-- V1 does not build pinned slots, flight or cross-zone wings, elite-only
-- chrome, or a count-variant layout. Chrome (ApplyNeonChrome, Light 73%) sits
-- on the wrap only: one rim, one glow. The active-quest top row uses a 0.92
-- fill that fades to the 0.73 body over 16 px. Gold is only the top-pick star. Elite
-- is an orange + only. Live arrows use C_Timer.NewTicker(0.1), never OnUpdate,
-- and reuse G.compass / G.aimTexture (or the same angle formula) plus NAV.yards.

local _, QM = ...
local NAV = QM.NAV

local LS = {}
NAV.LS = LS
QM.LS = LS

LS.W = 256
LS.TOP_H = 56
LS.ROW_H = 26
LS.GAP = 18           -- pixels under the minimap cluster
LS.LANES_GAP = -12    -- Three Lanes TOPRIGHT to this panel's TOPLEFT
LS.TICK = 0.1
LS.CAP = 3            -- default; settings.lodestarRows may be 1-4
LS.MEDIA = "Interface\\AddOns\\Questmeister\\media\\"
LS.FRIZ = "Fonts\\FRIZQT__.TTF"
LS.ARIAL = "Fonts\\ARIALN.TTF"

-- Lane colours match Three Lanes: Pick Up #87CCFF, Questing #B8A6FF, Turn In #7ED4A0.
LS.LANE = {
    pick = { key = "pick", rgb = { 0.52941176, 0.80000000, 1.00000000 }, word = "PICK UP", verb = "Pick up", glyph = "glyph-pick" },
    quest = { key = "quest", rgb = { 0.72156863, 0.65098039, 1.00000000 }, word = "QUESTING", verb = "Quest", glyph = "glyph-quest" },
    turn = { key = "turn", rgb = { 0.49411765, 0.83137255, 0.62745098 }, word = "TURN IN", verb = "Turn in", glyph = "glyph-turn" },
}
LS.STAR_COL = { 0.957, 0.773, 0.259 } -- #F4C542
LS.ELITE_COL = { 1.000, 0.541176, 0.239216 } -- #FF8A3D, elite + only; no orange chrome
LS.MUTE = { 0.84, 0.90, 0.96 }
LS.FLY_H = 40
LS.FLY_GAP = 8

local function public(v)
    if type(QM.public) == "function" then
        return QM.public(v)
    end
    return v
end

local function pcallVal(fn, ...)
    if type(QM.pcallVal) == "function" then
        return QM.pcallVal(fn, ...)
    end
    if type(fn) ~= "function" then
        return nil
    end
    local ok, a, b, c, d = pcall(fn, ...)
    if not ok then
        return nil
    end
    return a, b, c, d
end

local function asNumber(v)
    if type(QM.asNumber) == "function" then
        return QM.asNumber(v)
    end
    return tonumber(v)
end

local function settingOn(key)
    return NAV.on and NAV.on(key)
end

local function rowCap()
    local n = 3
    if NAV.num then
        n = NAV.num("lodestarRows", 1, 4) or 3
    elseif QM.db then
        local s = QM.db().settings
        n = tonumber(s and s.lodestarRows) or 3
    end
    if n < 1 then
        n = 1
    elseif n > 4 then
        n = 4
    end
    return n
end

function LS.laneColor(key)
    local L = LS.LANE[key or ""] or LS.LANE.quest
    return L.rgb[1], L.rgb[2], L.rgb[3]
end

local function setFont(fs, path, size, flags)
    if not fs or not fs.SetFont then
        return
    end
    local ok, set = pcall(fs.SetFont, fs, path, size, flags or "")
    local have = fs.GetFont and fs:GetFont()
    if not ok or set == false or not have then
        local fallback = rawget(_G, "GameFontHighlightSmall")
        if fallback and fs.SetFontObject then
            pcall(fs.SetFontObject, fs, fallback)
        end
    end
end

local function shadow(fs)
    if not fs then
        return
    end
    pcall(fs.SetShadowColor, fs, 0, 0, 0, 1)
    pcall(fs.SetShadowOffset, fs, 1, -1)
end

-- ------------------------------------------------------------------ arrows
-- Same angle as Guide.lua's live arrow: G.compass's second return minus facing.
function LS.arrowAngle(here, dest, facing)
    local G = NAV.G
    if not (G and G.compass) then
        return nil
    end
    local _, ang = G.compass(here, dest)
    if type(ang) ~= "number" or type(facing) ~= "number" then
        return nil
    end
    return ang - facing
end

function LS.aimTexture(tex, here, dest, facing, rgb)
    if not tex then
        return false
    end
    if rgb then
        pcall(tex.SetVertexColor, tex, rgb[1], rgb[2], rgb[3], 1)
    end
    local rot = LS.arrowAngle(here, dest, facing)
    if type(rot) ~= "number" then
        return false
    end
    if NAV.G and NAV.G.aimTexture then
        return NAV.G.aimTexture(tex, here, dest, facing, rgb) and true or false
    end
    pcall(tex.SetRotation, tex, rot)
    return true
end

local function playerFacing()
    if not GetPlayerFacing then
        return nil
    end
    return public(pcallVal(GetPlayerFacing))
end

local function yardsText(entry, here)
    local G = NAV.G
    if G and G.st and G.st.qid and asNumber(G.st.qid) == entry.qid and G.BarInfo then
        local info = G.BarInfo()
        if info and type(info.dist) == "string" and info.dist ~= "" then
            -- Keep the leading "N yd" when BarInfo also adds a compass word.
            local n = info.dist:match("^(%d+) yd")
            if n then
                return n .. " yd"
            end
            return info.dist
        end
    end
    local d = entry.yards
    if (not d) and here and entry.dest and NAV.yards then
        d = NAV.yards(here, entry.dest)
        entry.yards = d
    end
    if type(d) == "number" then
        return string.format("%d yd", math.floor(d + 0.5))
    end
    return ""
end

-- ------------------------------------------------------------------ collect
local function classify(row)
    if type(row) ~= "table" then
        return "quest"
    end
    if row.available then
        return "pick"
    end
    if row.turnin or (QM.questReadyForTurnIn and QM.questReadyForTurnIn(row)) then
        return "turn"
    end
    return "quest"
end

local function nearestPoint(row, lane, here)
    local PK = NAV.PK
    if not (PK and PK.targets) then
        if type(row.map) == "number" and type(row.x) == "number" then
            return { map = row.map, x = row.x, y = row.y, area = row.area }
        end
        return nil, nil, nil
    end
    local ok, t = pcall(PK.targets, row, lane)
    if not ok or type(t) ~= "table" then
        return nil, nil, nil
    end
    local best, bestD
    for _, p in ipairs(t.points or {}) do
        local d = here and NAV.yards and NAV.yards(here, p)
        if d and (not bestD or d < bestD) then
            best, bestD = p, d
        elseif not best then
            best = p
        end
    end
    return best, bestD, t
end

local function placeName(dest, t)
    if dest and type(dest.area) == "string" and dest.area ~= "" then
        return dest.area
    end
    if t and type(t.whoArea) == "string" and t.whoArea ~= "" then
        return t.whoArea
    end
    if dest and dest.map and QM.ZF and QM.ZF.mapName then
        return QM.ZF.mapName(dest.map)
    end
    if NAV.G and NAV.G.where and dest then
        return NAV.G.where(dest)
    end
    return nil
end

local function verbAndCount(row, lane, t)
    local L = LS.LANE[lane] or LS.LANE.quest
    if lane == "pick" then
        return L.verb, nil
    end
    if lane == "turn" then
        return L.verb, nil
    end
    local objs = type(row.objectives) == "table" and row.objectives or {}
    for _, o in ipairs(objs) do
        if not o.finished then
            local text = tostring(o.text or "")
            local num, need = o.num, o.needed
            if (not num or not need) and text ~= "" then
                local a, b = text:match("(%d+)%s*/%s*(%d+)")
                num, need = tonumber(a) or num, tonumber(b) or need
            end
            local count = (num and need) and string.format("%d/%d", num, need) or nil
            -- Prefer the objective's own verb (Kill, Collect, ...) when present.
            local word = text:match("^(%S+)")
            return (word and word ~= "" and word) or L.verb, count, text
        end
    end
    return L.verb, nil
end

local function shortTitle(row)
    return tostring(row.title or ("Quest " .. tostring(row.questID or "")))
end

-- One row record for the stack. Panel owns presentation only.
function LS.makeEntry(row, lane, starred, here)
    lane = lane or classify(row)
    local qid = asNumber(row.questID)
    local dest, yards, t = nearestPoint(row, lane, here)
    local verb, count, objText = verbAndCount(row, lane, t)
    local elite = row.isElite or (row.elite and true) or false
    if (not elite) and QM.questRowIsElite then
        elite = QM.questRowIsElite(row) and true or false
    end
    return {
        qid = qid,
        title = shortTitle(row),
        lane = lane,
        row = row,
        dest = dest,
        yards = yards,
        place = placeName(dest, t),
        verb = verb,
        count = count,
        objText = objText,
        elite = elite,
        starred = starred and true or false,
        who = t and t.who,
    }
end

function LS.collect(here)
    here = here or (NAV.playerPos and NAV.playerPos())
    local cap = rowCap()
    local seen, list = {}, {}

    local function add(row, lane, starred)
        if type(row) ~= "table" then
            return
        end
        local qid = asNumber(row.questID)
        if not qid or seen[qid] then
            return
        end
        seen[qid] = true
        list[#list + 1] = LS.makeEntry(row, lane, starred, here)
    end

    -- Guided quest always claimed first so it can sit in the top slot.
    local guidedQid
    if NAV.G and NAV.G.st and NAV.G.st.qid then
        guidedQid = asNumber(NAV.G.st.qid)
    end

    local allRows = {}
    if QM.readLiveQuestLog then
        local ok, rows = pcall(QM.readLiveQuestLog)
        if ok and type(rows) == "table" then
            allRows = rows
        end
    end

    local groups
    if QM.prepareQuestLogGroups then
        local ok, g = pcall(QM.prepareQuestLogGroups)
        if ok and type(g) == "table" then
            groups = g
        end
    end

    -- Pick-ups from the Zone Feed lists on each zone group (available recs).
    if type(groups) == "table" then
        for _, g in ipairs(groups) do
            local recs = g.recs or {}
            local first = true
            for _, rec in ipairs(recs) do
                if rec.available then
                    add(rec, "pick", first and g.current)
                    first = false
                end
            end
        end
    end

    -- Log rows: ready turn-ins, then in-progress.
    local suggest
    if NAV.TL and NAV.TL.nearestQuestTitle and type(groups) == "table" then
        suggest = NAV.TL.nearestQuestTitle(groups, here)
    end
    for _, row in ipairs(allRows) do
        local lane = classify(row)
        if lane == "turn" then
            add(row, "turn", false)
        elseif lane == "quest" then
            add(row, "quest", suggest and row.title == suggest)
        end
    end

    -- Sort: guided first, then nearest. Cap after the sort.
    local function yardsOf(e)
        return type(e.yards) == "number" and e.yards or 1e9
    end
    table.sort(list, function(a, b)
        local ag = guidedQid and a.qid == guidedQid
        local bg = guidedQid and b.qid == guidedQid
        if ag ~= bg then
            return ag
        end
        return yardsOf(a) < yardsOf(b)
    end)

    if LS.chosen then
        -- After a click, keep that quest in the top slot even if a previous
        -- guide is still mid-swap. The live guide catches up via Select.
        for i, e in ipairs(list) do
            if e.qid == LS.chosen and i > 1 then
                table.remove(list, i)
                table.insert(list, 1, e)
                break
            end
        end
    elseif guidedQid then
        LS.chosen = guidedQid
    end

    local out = {}
    for i = 1, math.min(cap, #list) do
        out[i] = list[i]
    end
    if out[1] then
        LS.applyFlight(out[1])
    end
    return out
end

-- ------------------------------------------------------------------ chrome / rows
local function clusterFrame()
    return rawget(_G, "MinimapCluster") or rawget(_G, "Minimap")
end

function LS.anchor(f)
    f = f or LS.frame
    if not f then
        return
    end
    local cluster = clusterFrame()
    f:ClearAllPoints()
    if cluster then
        f:SetPoint("TOPRIGHT", cluster, "BOTTOMRIGHT", 0, -LS.GAP)
    else
        -- No cluster yet: sit in the upper-right, still not at the top edge.
        local parent = rawget(_G, "UIParent") or f:GetParent()
        f:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -24, -160)
    end
end

local function makeRow(parent, i)
    local r = CreateFrame("Button", "QuestmeisterLodestarRow" .. i, parent)
    r:SetWidth(LS.W)
    r:SetHeight(LS.ROW_H)
    r:EnableMouse(true)
    r:RegisterForClicks("LeftButtonUp")
    r._idx = i

    r.wash = r:CreateTexture(nil, "BACKGROUND")
    r.wash:SetAllPoints(r)
    if r.wash.SetColorTexture then
        r.wash:SetColorTexture(1, 1, 1, 0)
    end
    r.wash:Hide()

    r.accent = r:CreateTexture(nil, "BORDER")
    r.accent:SetWidth(3)
    r.accent:SetPoint("TOPLEFT", r, "TOPLEFT", 0, 0)
    r.accent:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 0, 0)
    if r.accent.SetColorTexture then
        r.accent:SetColorTexture(1, 1, 1, 1)
    end
    r.accent:Hide()

    r.div = r:CreateTexture(nil, "ARTWORK")
    r.div:SetHeight(1)
    r.div:SetPoint("TOPLEFT", r, "TOPLEFT", 8, 0)
    r.div:SetPoint("TOPRIGHT", r, "TOPRIGHT", -8, 0)
    if r.div.SetColorTexture then
        r.div:SetColorTexture(0.52941176, 0.80000000, 1.00000000, 0.16)
    end
    r.div:Hide()

    r.ring = r:CreateTexture(nil, "ARTWORK")
    r.ring:SetTexture(LS.MEDIA .. "qm-ring")

    r.arrow = r:CreateTexture(nil, "OVERLAY")
    r.arrow:SetTexture("Interface\\Minimap\\MinimapArrow")

    r.glyph = r:CreateTexture(nil, "ARTWORK")
    r.glyph:SetSize(12, 12)

    r.line1 = r:CreateFontString(nil, "OVERLAY")
    setFont(r.line1, LS.FRIZ, 13) -- base font so a later SetText never hits an unset font
    r.line1:SetJustifyH("LEFT")
    r.line1:SetJustifyV("MIDDLE")
    pcall(r.line1.SetWordWrap, r.line1, false)
    shadow(r.line1)

    r.line2 = r:CreateFontString(nil, "OVERLAY")
    setFont(r.line2, LS.ARIAL, 12) -- base font so a later SetText never hits an unset font
    r.line2:SetJustifyH("LEFT")
    r.line2:SetJustifyV("MIDDLE")
    pcall(r.line2.SetWordWrap, r.line2, false)
    shadow(r.line2)

    r.yards = r:CreateFontString(nil, "OVERLAY")
    setFont(r.yards, LS.ARIAL, 12) -- base font so a later SetText never hits an unset font
    r.yards:SetJustifyH("RIGHT")
    r.yards:SetJustifyV("MIDDLE")
    shadow(r.yards)

    r.chip = r:CreateFontString(nil, "OVERLAY")
    setFont(r.chip, LS.ARIAL, 9) -- base font so a later SetText never hits an unset font
    r.chip:SetJustifyH("RIGHT")
    r.chip:SetJustifyV("MIDDLE")
    shadow(r.chip)

    r.star = r:CreateFontString(nil, "OVERLAY")
    r.star:SetJustifyH("CENTER")
    pcall(r.star.SetTextColor, r.star, LS.STAR_COL[1], LS.STAR_COL[2], LS.STAR_COL[3])
    setFont(r.star, LS.ARIAL, 11) -- font before text: SetText errors on a fontless string
    r.star:SetText((NAV.STAR) or "\226\152\133") -- U+2605 when NAV.STAR is not yet set
    r.star:Hide()

    r.plus = r:CreateFontString(nil, "OVERLAY")
    setFont(r.plus, LS.FRIZ, 13)
    r.plus:SetJustifyH("CENTER")
    pcall(r.plus.SetTextColor, r.plus, LS.ELITE_COL[1], LS.ELITE_COL[2], LS.ELITE_COL[3])
    r.plus:SetText("+")
    r.plus:Hide()

    r.wing = r:CreateTexture(nil, "OVERLAY")
    r.wing:SetTexture(LS.MEDIA .. "glyph-wing")
    r.wing:SetSize(16, 16)
    r.wing:Hide()

    r:SetScript("OnEnter", function(self)
        LS.hover = self
        LS.paintRowState(self)
        LS.syncWrapState()
        if GameTooltip then
            pcall(GameTooltip.SetOwner, GameTooltip, self, "ANCHOR_LEFT")
            pcall(GameTooltip.SetText, GameTooltip, "Click to open Three Lanes on this quest.", 1, 1, 1)
            pcall(GameTooltip.Show, GameTooltip)
        end
    end)
    r:SetScript("OnLeave", function(self)
        if LS.hover == self then
            LS.hover = nil
        end
        LS.paintRowState(self)
        LS.syncWrapState()
        if GameTooltip and GameTooltip.Hide then
            GameTooltip:Hide()
        end
    end)
    r:SetScript("OnClick", function(self)
        if self.entry then
            LS.click(self.entry)
        end
    end)
    return r
end

local function layoutRow(r, guided)
    r._guided = guided
    r:SetHeight(guided and LS.TOP_H or LS.ROW_H)
    r:SetWidth(LS.W)
    if guided then
        r.ring:SetSize(44, 44)
        r.ring:ClearAllPoints()
        r.ring:SetPoint("LEFT", r, "LEFT", 6, 0)
        r.arrow:SetSize(28, 28)
        r.arrow:ClearAllPoints()
        r.arrow:SetPoint("CENTER", r.ring, "CENTER", 0, 0)
        r.wing:ClearAllPoints()
        r.wing:SetPoint("BOTTOMRIGHT", r.ring, "BOTTOMRIGHT", 3, -2)
        r.glyph:Hide()
        setFont(r.line1, LS.FRIZ, 13)
        setFont(r.line2, LS.ARIAL, 12)
        setFont(r.yards, LS.ARIAL, 12)
        setFont(r.chip, LS.ARIAL, 9)
        r.line1:ClearAllPoints()
        r.line1:SetPoint("TOPLEFT", r.ring, "TOPRIGHT", 8, -6)
        r.line1:SetPoint("RIGHT", r, "RIGHT", -10, 0)
        r.chip:ClearAllPoints()
        r.chip:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -10, 8)
        r.chip:Show()
        r.yards:ClearAllPoints()
        r.yards:SetPoint("BOTTOMLEFT", r.ring, "BOTTOMRIGHT", 8, 8)
        r.line2:ClearAllPoints()
        r.line2:SetPoint("LEFT", r.yards, "RIGHT", 8, 0)
        r.line2:SetPoint("RIGHT", r.chip, "LEFT", -6, 0)
        r.line2:Show()
        r.star:ClearAllPoints()
        r.star:SetPoint("LEFT", r.line1, "LEFT", 0, 0)
    else
        r.ring:SetSize(20, 20)
        r.ring:ClearAllPoints()
        r.ring:SetPoint("LEFT", r, "LEFT", 8, 0)
        r.arrow:SetSize(16, 16)
        r.arrow:ClearAllPoints()
        r.arrow:SetPoint("CENTER", r.ring, "CENTER", 0, 0)
        r.glyph:ClearAllPoints()
        r.glyph:SetPoint("LEFT", r.ring, "RIGHT", 6, 0)
        r.glyph:SetSize(12, 12)
        r.glyph:Show()
        r.wing:Hide()
        setFont(r.line1, LS.ARIAL, 12)
        setFont(r.yards, LS.ARIAL, 12)
        r.chip:Hide()
        r.line2:Hide()
        r.yards:ClearAllPoints()
        r.yards:SetPoint("RIGHT", r, "RIGHT", -10, 0)
        r.line1:ClearAllPoints()
        r.line1:SetPoint("LEFT", r.glyph, "RIGHT", 6, 0)
        r.line1:SetPoint("RIGHT", r.yards, "LEFT", -8, 0)
        r.star:ClearAllPoints()
        r.star:SetPoint("RIGHT", r.yards, "LEFT", -4, 0)
    end
end

local function lanesOpen()
    local f = NAV.TL and NAV.TL.frame
    return f and f.IsShown and f:IsShown()
end

function LS.paintRowState(r)
    if not r then
        return
    end
    local e = r.entry
    local cr, cg, cb = 0.53, 0.80, 1
    if e then
        cr, cg, cb = LS.laneColor(e.lane)
    end
    local selected = e and LS.chosen == e.qid and lanesOpen()
    local hot = (LS.hover == r)
    if hot or selected then
        if r.wash.SetColorTexture then
            -- Lane-colour wash: stronger at the left, fading across the row.
            r.wash:SetColorTexture(cr, cg, cb, selected and 0.16 or 0.12)
        end
        r.wash:Show()
    else
        r.wash:Hide()
    end
    if selected then
        if r.accent.SetColorTexture then
            r.accent:SetColorTexture(cr, cg, cb, 1)
        end
        r.accent:Show()
    else
        r.accent:Hide()
    end
end

function LS.paintEntry(r, entry, guided, showDiv)
    r.entry = entry
    layoutRow(r, guided)
    if showDiv then
        r.div:Show()
    else
        r.div:Hide()
    end
    if not entry then
        r:Hide()
        return
    end
    local L = LS.LANE[entry.lane] or LS.LANE.quest
    local cr, cg, cb = L.rgb[1], L.rgb[2], L.rgb[3]
    pcall(r.ring.SetVertexColor, r.ring, cr, cg, cb, 1)
    pcall(r.arrow.SetVertexColor, r.arrow, cr, cg, cb, 1)
    if not guided then
        r.glyph:SetTexture(LS.MEDIA .. L.glyph)
        pcall(r.glyph.SetVertexColor, r.glyph, cr, cg, cb, 1)
        r.glyph:Show()
    end
    local title = entry.title or ""
    if guided then
        local head = (entry.verb and (entry.verb .. " ") or "") .. title
        if entry.count then
            head = head .. " " .. entry.count
        end
        r.line1:SetText(head)
        pcall(r.line1.SetTextColor, r.line1, cr, cg, cb)
        r.line2:SetText(entry.place or "")
        pcall(r.line2.SetTextColor, r.line2, LS.MUTE[1], LS.MUTE[2], LS.MUTE[3])
        r.chip:SetText(L.word)
        pcall(r.chip.SetTextColor, r.chip, cr, cg, cb)
        r.chip:Show()
    else
        local line = (entry.verb and (entry.verb .. " ") or "") .. title
        r.line1:SetText(line)
        pcall(r.line1.SetTextColor, r.line1, cr, cg, cb)
    end
    r.yards:SetText(yardsText(entry, NAV.playerPos and NAV.playerPos()))
    pcall(r.yards.SetTextColor, r.yards, LS.MUTE[1], LS.MUTE[2], LS.MUTE[3])
    LS.placeMarks(r, entry)
    if guided and entry.flight and r.wing then
        pcall(r.wing.SetVertexColor, r.wing, cr, cg, cb, 1)
        r.wing:Show()
    elseif r.wing then
        r.wing:Hide()
    end
    r:Show()
    LS.paintRowState(r)
end

function LS.syncWrapState()
    local f = LS.frame
    if not (f and QM.SetNeonState) then
        return
    end
    local state = "idle"
    if lanesOpen() and LS.chosen then
        state = "selected"
    elseif LS.hover then
        state = "hover"
    end
    QM.SetNeonState(f, state)
end

-- ------------------------------------------------------------------ ticker (never OnUpdate)
function LS.cancelTicker()
    if LS.ticker then
        LS.ticker:Cancel()
        LS.ticker = nil
    end
end

function LS.aimAll()
    local here = NAV.playerPos and NAV.playerPos()
    local facing = playerFacing()
    for _, r in ipairs(LS.rows or {}) do
        if r:IsShown() and r.entry then
            r.yards:SetText(yardsText(r.entry, here))
            if here and r.entry.dest then
                local L = LS.LANE[r.entry.lane] or LS.LANE.quest
                LS.aimTexture(r.arrow, here, r.entry.dest, facing, L.rgb)
            end
        end
    end
end

function LS.startTicker()
    if LS.ticker or not (C_Timer and C_Timer.NewTicker) then
        return
    end
    LS.ticker = C_Timer.NewTicker(LS.TICK, function()
        if not (LS.frame and LS.frame:IsShown()) then
            LS.cancelTicker()
            return
        end
        local ok, err = pcall(LS.aimAll)
        if not ok then
            LS.cancelTicker()
            if NAV.P then
                NAV.P("Lodestar live update stopped after an error: " .. tostring(err))
            end
        end
    end)
end

-- ------------------------------------------------------------------ Three Lanes
function LS.watchLanes(f)
    if not f or f._lsHooked then
        return
    end
    f._lsHooked = true
    f:HookScript("OnHide", function()
        LS.onLanesClosed()
    end)
    f:HookScript("OnShow", function()
        LS.onLanesOpened()
    end)
end

function LS.placeLanes()
    local T = NAV.TL
    if not T then
        return nil
    end
    local f = T.ensure and T.ensure() or T.frame
    if not (f and LS.frame) then
        return nil
    end
    LS.watchLanes(f)
    f:ClearAllPoints()
    f:SetPoint("TOPRIGHT", LS.frame, "TOPLEFT", LS.LANES_GAP, 0)
    return f
end

-- Robin's Lanes:Select(questId). The real entry is NAV.TL.Select.
function LS.click(entry)
    if not entry or not entry.qid then
        return
    end
    LS.chosen = entry.qid
    LS.placeLanes()
    local T = NAV.TL
    if T and T.Select then
        T.Select(entry.qid, entry.row, entry.lane)
    elseif T and T.markSelected then
        -- Fall back: paint the selection, then the existing click path.
        local f = T.ensure and T.ensure() or T.frame
        if f then
            f:Show()
        end
        T.markSelected(entry.qid)
        if NAV.on and NAV.on("pickerMode") and NAV.PK and NAV.PK.Open then
            NAV.PK.Open(entry.row, entry.lane)
        elseif QM.clickQuestLogButton then
            QM.clickQuestLogButton({ questRow = entry.row, laneKey = entry.lane }, "LeftButton")
        end
    end
    LS.rebuild(true)
    LS.syncWrapState()
end

-- Called when Three Lanes hides (Escape, the X, or a toggle). Do not stop
-- the guide and do not hide this panel.
function LS.onLanesClosed()
    LS.syncWrapState()
    for _, r in ipairs(LS.rows or {}) do
        LS.paintRowState(r)
    end
    LS.syncFlightBar()
    if NAV.Bar and NAV.Bar.anchor then
        pcall(NAV.Bar.anchor)
    end
end

function LS.onLanesOpened()
    LS.syncWrapState()
    for _, r in ipairs(LS.rows or {}) do
        LS.paintRowState(r)
    end
    LS.syncFlightBar()
    if NAV.Bar and NAV.Bar.anchor then
        pcall(NAV.Bar.anchor)
    end
end

-- ------------------------------------------------------------------ paint / life cycle
local function rowsReady()
    if not LS.rows then
        return false
    end
    for i = 1, 4 do
        if not LS.rows[i] then
            return false
        end
    end
    return true
end
LS.rowsReady = rowsReady

function LS.ensure()
    if LS.frame then
        if not rowsReady() then
            -- An earlier build of the rows failed part way: make the missing ones now.
            LS.rows = LS.rows or {}
            for i = 1, 4 do
                if not LS.rows[i] then
                    local ok, r = pcall(makeRow, LS.frame, i)
                    if ok and r then
                        LS.rows[i] = r
                        r:Hide()
                    end
                end
            end
        end
        return LS.frame
    end
    local f = CreateFrame("Frame", "QuestmeisterLodestar", UIParent)
    f:SetWidth(LS.W)
    f:SetHeight(LS.TOP_H)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:Hide()
    LS.anchor(f)
    if QM.ApplyNeonChrome then
        QM.ApplyNeonChrome(f, { fill = "light", state = "idle" })
    end
    LS.frame = f
    LS.rows = {}
    for i = 1, 4 do
        local r = makeRow(f, i)
        LS.rows[i] = r
        r:Hide()
    end
    f:SetScript("OnShow", function()
        LS.startTicker()
        if NAV.Bar and NAV.Bar.anchor then
            pcall(NAV.Bar.anchor)
        end
    end)
    f:SetScript("OnHide", function()
        LS.cancelTicker()
        if LS.flightBar then
            LS.flightBar:Hide()
        end
        if NAV.Bar and NAV.Bar.anchor then
            pcall(NAV.Bar.anchor)
        end
    end)
    f:RegisterEvent("PLAYER_ENTERING_WORLD")
    f:RegisterEvent("QUEST_LOG_UPDATE")
    f:RegisterEvent("QUEST_ACCEPTED")
    f:RegisterEvent("QUEST_TURNED_IN")
    f:RegisterEvent("QUEST_REMOVED")
    f:RegisterEvent("ZONE_CHANGED")
    f:RegisterEvent("ZONE_CHANGED_NEW_AREA")
    f:SetScript("OnEvent", function(_, ev)
        if ev == "PLAYER_ENTERING_WORLD" then
            LS.anchor()
        end
        LS.queueRebuild()
    end)
    return f
end

function LS.paint(entries)
    local f = LS.ensure()
    if not rowsReady() then
        return
    end
    entries = entries or LS.entries or {}
    if entries[1] then
        LS.applyFlight(entries[1])
    end
    LS.entries = entries
    local n = #entries
    local h = 0
    if n == 0 then
        h = LS.ROW_H
        -- Empty state: one quiet line so the wrap still has a body.
        local r = LS.rows[1]
        r.entry = nil
        layoutRow(r, false)
        r.div:Hide()
        r.glyph:Hide()
        r.ring:Hide()
        r.arrow:Hide()
        r.star:Hide()
        if r.plus then
            r.plus:Hide()
        end
        if r.wing then
            r.wing:Hide()
        end
        r.chip:Hide()
        r.line2:Hide()
        r.accent:Hide()
        r.wash:Hide()
        r.yards:SetText("")
        setFont(r.line1, LS.ARIAL, 12)
        r.line1:ClearAllPoints()
        r.line1:SetPoint("LEFT", r, "LEFT", 12, 0)
        r.line1:SetPoint("RIGHT", r, "RIGHT", -12, 0)
        r.line1:SetText("No nearby quests")
        pcall(r.line1.SetTextColor, r.line1, 0.62, 0.70, 0.76)
        r:Show()
        for i = 2, 4 do
            LS.rows[i]:Hide()
            LS.rows[i].entry = nil
        end
    else
        h = LS.TOP_H + LS.ROW_H * math.max(0, n - 1)
        local y = 0
        for i = 1, 4 do
            local r = LS.rows[i]
            local e = entries[i]
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -y)
            if e then
                r.ring:Show()
                r.arrow:Show()
                LS.paintEntry(r, e, i == 1, i > 1)
                y = y + r:GetHeight()
            else
                r.entry = nil
                r:Hide()
            end
        end
    end
    f:SetHeight(h)
    f:SetWidth(LS.W)
    LS.applyHeaderBand(f)
    LS.syncWrapState()
    LS.aimAll()
    LS.syncFlightBar()
    return f
end

function LS.rebuild(keepList)
    if not settingOn("lodestar") then
        if LS.frame then
            LS.frame:Hide()
        end
        LS.cancelTicker()
        return
    end
    local f = LS.ensure()
    if not rowsReady() then
        -- Rows could not be made (see the chat log); stay hidden rather than error every sync.
        f:Hide()
        LS.cancelTicker()
        return
    end
    local entries = keepList and LS.entries or LS.collect()
    if keepList and (not entries or #entries == 0) then
        entries = LS.collect()
    end
    LS.paint(entries)
    LS.anchor(f)
    f:Show()
    LS.startTicker()
end

function LS.queueRebuild()
    if LS._pending or not (C_Timer and C_Timer.After) then
        if not (C_Timer and C_Timer.After) then
            LS.rebuild()
        end
        return
    end
    LS._pending = true
    C_Timer.After(0.05, function()
        LS._pending = false
        LS.rebuild()
    end)
end

function LS.sync()
    if settingOn("lodestar") then
        LS.rebuild()
    else
        if LS.frame then
            LS.frame:Hide()
        end
        LS.cancelTicker()
    end
    if NAV.Bar and NAV.Bar.anchor then
        pcall(NAV.Bar.anchor)
    end
end

function LS.enabled()
    return settingOn("lodestar") and LS.frame and LS.frame:IsShown()
end

-- Glow lives on the wrap only. Used by the stub tests.
function LS.applyHeaderBand(f)
    f = f or LS.frame
    -- The compact flight bar stays plain Light 0.73; the band is wrap-only.
    if f and f == LS.flightBar then
        return
    end
    if f and QM.ApplyNeonHeaderBand then
        QM.ApplyNeonHeaderBand(f, LS.TOP_H)
    end
end

function LS.wrapHasChrome()
    local neo = QM.NeonInfo and QM.NeonInfo(LS.frame)
    return neo and neo.glow and neo.rim and true or false
end

function LS.rowHasChrome(r)
    return r and r._neon and true or false
end


-- ------------------------------------------------------------------ V2 states
-- Elite + and the gold star sit immediately after the name, never as chrome.
-- GetStringWidth is used when the client (or a stub) supplies it.
local function textWidth(fs)
    if fs and fs.GetStringWidth then
        local w = fs:GetStringWidth()
        if type(w) == "number" and w > 0 then
            return w
        end
    end
    local s = fs and fs.GetText and fs:GetText()
    if type(s) == "string" then
        return #s * 7
    end
    return 0
end

function LS.placeMarks(r, entry)
    if not r then
        return
    end
    if r.plus then
        r.plus:Hide()
    end
    if r.star then
        r.star:Hide()
    end
    if not entry then
        return
    end
    local dx = textWidth(r.line1) + 4
    if entry.elite and r.plus then
        r.plus:ClearAllPoints()
        r.plus:SetPoint("LEFT", r.line1, "LEFT", dx, 0)
        pcall(r.plus.SetTextColor, r.plus, LS.ELITE_COL[1], LS.ELITE_COL[2], LS.ELITE_COL[3])
        r.plus:Show()
        if entry.starred and r.star then
            r.star:ClearAllPoints()
            r.star:SetPoint("LEFT", r.plus, "RIGHT", 4, 0)
            r.star:Show()
        end
    elseif entry.starred and r.star then
        r.star:ClearAllPoints()
        r.star:SetPoint("LEFT", r.line1, "LEFT", dx, 0)
        r.star:Show()
    end
end

-- Read the current flight leg from the guide. No new router.
function LS.flightCopy()
    local G = NAV.G
    if G and G.flightCopy then
        return G.flightCopy()
    end
    return nil
end

function LS.applyFlight(entry)
    if type(entry) ~= "table" then
        return entry
    end
    local c = LS.flightCopy()
    local st = NAV.G and NAV.G.st
    if not (c and st and asNumber(st.qid) == entry.qid) then
        entry.flight = nil
        return entry
    end
    entry.flight = c
    entry.verb = c.verb
    entry.title = c.who
    entry.count = nil
    entry.dest = c.dest
    entry.place = c.place
    if NAV.yards and NAV.playerPos and c.dest then
        entry.yards = NAV.yards(NAV.playerPos(), c.dest)
    end
    return entry
end

function LS.ensureFlightBar()
    if LS.flightBar then
        return LS.flightBar
    end
    local parent = LS.frame or rawget(_G, "UIParent")
    local f = CreateFrame("Frame", "QuestmeisterLodestarFlightBar", parent or UIParent)
    f:SetWidth(LS.W)
    f:SetHeight(LS.FLY_H)
    f:SetFrameStrata("MEDIUM")
    f:EnableMouse(true)
    f:Hide()
    if QM.ApplyNeonChrome then
        QM.ApplyNeonChrome(f, { fill = "light", state = "idle" })
    end
    f.title = f:CreateFontString(nil, "OVERLAY")
    setFont(f.title, LS.FRIZ, 13)
    f.title:SetJustifyH("LEFT")
    shadow(f.title)
    f.title:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -6)
    f.title:SetPoint("RIGHT", f, "RIGHT", -28, 0)

    f.yards = f:CreateFontString(nil, "OVERLAY")
    setFont(f.yards, LS.ARIAL, 12)
    f.yards:SetJustifyH("LEFT")
    shadow(f.yards)
    f.yards:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 12, 6)

    f.hop = f:CreateFontString(nil, "OVERLAY")
    setFont(f.hop, LS.ARIAL, 12)
    f.hop:SetJustifyH("LEFT")
    shadow(f.hop)
    f.hop:SetPoint("LEFT", f.yards, "RIGHT", 8, 0)

    f.tag = f:CreateFontString(nil, "OVERLAY")
    setFont(f.tag, LS.ARIAL, 10)
    f.tag:SetJustifyH("RIGHT")
    shadow(f.tag)
    f.tag:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -28, 6)

    local close = CreateFrame("Button", nil, f)
    close:SetWidth(16)
    close:SetHeight(16)
    close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -6)
    close.t = close:CreateFontString(nil, "OVERLAY")
    setFont(close.t, LS.ARIAL, 12)
    close.t:SetPoint("CENTER", close, "CENTER", 0, 0)
    close.t:SetText("X")
    close:SetScript("OnClick", function()
        -- Hide only this compact bar; the route keeps running.
        LS.flightBarClosed = true
        f:Hide()
        if NAV.Bar and NAV.Bar.anchor then
            pcall(NAV.Bar.anchor)
        end
    end)
    f.close = close
    f:SetScript("OnHide", function()
        if NAV.Bar and NAV.Bar.anchor then
            pcall(NAV.Bar.anchor)
        end
    end)
    LS.flightBar = f
    return f
end

function LS.syncFlightBar()
    local c = nil
    local top = LS.entries and LS.entries[1]
    if top and top.flight then
        c = top.flight
    else
        c = LS.flightCopy()
        if c and top then
            c = (asNumber((NAV.G and NAV.G.st and NAV.G.st.qid)) == top.qid) and c or nil
        end
    end
    local lanes = NAV.TL and NAV.TL.frame
    local lanesUp = lanes and lanes.IsShown and lanes:IsShown()
    if not (c and LS.frame and LS.frame:IsShown()) or lanesUp or LS.flightBarClosed then
        if LS.flightBar then
            LS.flightBar:Hide()
        end
        if NAV.Bar and NAV.Bar.anchor then
            pcall(NAV.Bar.anchor)
        end
        return
    end
    LS.flightBarClosed = nil
    local f = LS.ensureFlightBar()
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", LS.frame, "BOTTOMLEFT", 0, -LS.FLY_GAP)
    f:SetWidth(LS.W)
    f:SetHeight(LS.FLY_H)
    f.title:SetText(c.line or ("Fly to " .. tostring(c.who or "")))
    pcall(f.title.SetTextColor, f.title, LS.MUTE[1], LS.MUTE[2], LS.MUTE[3])
    local here = NAV.playerPos and NAV.playerPos()
    local yards = (top and yardsText(top, here)) or ""
    local dir
    if here and c.dest and NAV.G and NAV.G.compass then
        dir = NAV.G.compass(here, c.dest)
        if dir == "here" then
            dir = nil
        end
    end
    if dir and yards ~= "" then
        yards = yards .. " " .. dir
    end
    f.yards:SetText(yards)
    if c.hop and c.hop ~= "" then
        f.hop:SetText("then " .. tostring(c.hop))
        f.hop:Show()
    else
        f.hop:SetText("")
        f.hop:Hide()
    end
    f.tag:SetText(c.tag and string.upper(c.tag) or "FLIGHT")
    f:Show()
    if NAV.Bar and NAV.Bar.Update and NAV.G and NAV.G.BarInfo then
        -- Refresh the wide bar so, when Three Lanes is later opened, it
        -- already carries the same copy. It stays hidden while this bar is up.
        pcall(NAV.Bar.Update, NAV.G.BarInfo(), true)
    elseif NAV.Bar and NAV.Bar.anchor then
        pcall(NAV.Bar.anchor)
    end
end

-- Show the stack shortly after login when the setting is on.
local boot = CreateFrame("Frame")
boot:RegisterEvent("PLAYER_LOGIN")
boot:RegisterEvent("PLAYER_ENTERING_WORLD")
boot:SetScript("OnEvent", function()
    if C_Timer and C_Timer.After then
        C_Timer.After(0.2, function()
            LS.sync()
        end)
    else
        LS.sync()
    end
end)
