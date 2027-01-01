-- Questmeister Lodestar.lua (0.2.5.8): the minimized Pick Up / Questing / Turn In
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
LS.TOP_H = 56         -- 0.2.7.27: hero height, from the approved Lodestar v2 mockup
LS.HERO_PAD = 6
LS.HERO_DISC = 44     -- dark disc under the hero arrow
LS.HERO_ARROW = 25    -- arrow inside the disc (mockup: smaller inside the ring)
LS.HERO_TEXT_X = 58   -- hero text starts here
LS.LIST_H = 26        -- compact rows under the hero
LS.THEN_H = 16        -- the "Then:" line under the hero
LS.BAR_GAP = 6        -- least gap between the panel and a side action bar
LS.ROW_H = 26
LS.BOTTOM_PAD = 10    -- 0.2.7.28: less empty space under the last row (was 15)
LS.TOGGLE_W = 22      -- list toggle, sits just left of the wrap
LS.TOGGLE_GAP = 4
LS.GAP = 18           -- pixels under the minimap cluster
LS.LANES_GAP = -12    -- Three Lanes TOPRIGHT to this panel's TOPLEFT
LS.TICK = 0.2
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
LS.MOCK_STAR = "|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_1:10:10|t" -- 10 px star, as in the mockup
LS.MOCK_PALE = { 0.784, 0.831, 1.000 }   -- #C8D4FF hero and row arrows
LS.MOCK_CHIP = { 0.784, 0.863, 0.941 }   -- #C8DCF0 chip word and glyph
LS.MOCK_STEEL = { 0.725, 0.765, 0.812 }  -- steel ring, row rings
LS.ROW_RING_COL = { 0.529, 0.800, 1.000 } -- 0.2.7.29: #87CCFF row rings, matching the rim
LS.ROW_ARROW = 11                         -- 0.2.7.29: between 9 and 14, as chosen
LS.ROW_ARROW_COL = { 0.659, 0.863, 1.000 } -- 0.2.7.29: #A8DCFF row arrows, lighter so they read brighter
LS.STAR_COL = { 0.941, 0.627, 0.314 } -- #F0A050, the small top-pick star in the approved mockup
LS.ELITE = " |cffff8000+|r"
LS.MUTE = { 0.84, 0.90, 0.96 }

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

-- 0.2.7.12: on a flight-master or flight leg, the leg line of the active
-- row: "Flight master N yd \194\183 trip ~M min". The trip uses the route's own
-- travel-time rate (NAV.minutes: yards at the run speed). When no time can be
-- worked out, the trip yards are shown instead. nil when not on a flight leg.
local function flightLegText(entry)
    local G = NAV.G
    if not (G and G.st and G.st.qid and asNumber(G.st.qid) == entry.qid and G.BarInfo) then
        return nil
    end
    local st = G.st
    local stop = st.stops and st.stops[st.idx]
    if not (stop and stop.fly and not st.reached) then
        return nil
    end
    local info = G.BarInfo()
    local n = info and type(info.dist) == "string" and tonumber(info.dist:match("^(%d+) yd"))
    local dot = " \194\183 "
    local text = "Flight master"
    if not n then
        return text
    end
    text = text .. " " .. n .. " yd"
    local land, goal
    for k = st.idx, #st.stops do
        local q = st.stops[k]
        if q.verb == "fly" then
            land = q
        elseif land and not q.fly then
            goal = q
            break
        end
    end
    local here = NAV.playerPos and NAV.playerPos()
    local rest = land and goal and NAV.yards and NAV.yards(land, goal)
    if type(rest) ~= "number" then
        return text
    end
    local mins
    if NAV.minutes and here and land then
        local m1
        if stop.verb == "fly" then
            m1 = 0   -- aboard: the flight itself has no time estimate
        else
            m1 = NAV.minutes(here, stop)
        end
        local m2 = NAV.minutes(land, goal)
        if type(m1) == "number" and type(m2) == "number" then
            mins = m1 + m2
        end
    end
    if mins then
        text = text .. dot .. "trip ~" .. math.max(1, math.floor(mins + 0.5)) .. " min"
    else
        text = text .. dot .. "trip ~" .. math.floor(n + rest + 0.5) .. " yd"
    end
    return text
end

local function yardsText(entry, here)
    local G = NAV.G
    if G and G.st and G.st.qid and asNumber(G.st.qid) == entry.qid and G.BarInfo then
        -- 0.2.7.12: on a flight leg the bar distance is the walk to the flight
        -- master (or the flight itself), not the distance to the quest.
        local leg = flightLegText(entry)
        if leg then
            return leg
        end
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
        elseif lane == "quest" and not (QM.SUPPRESS and QM.SUPPRESS.is(row.questID)) then
            add(row, "quest", suggest and row.title == suggest)
        end
    end

    -- Sort: guided first, then steps in this zone, then other zones, then other
    -- continents; nearest first within each group. Cap after the sort.
    local G0 = NAV.G
    local function yardsOf(e)
        return type(e.yards) == "number" and e.yards or 1e9
    end
    -- 0.2.7.12: steps in another zone, then another continent, go below the
    -- steps in the player's zone. The guided or chosen quest keeps the top slot.
    local function awayRank(e)
        local d = e.dest
        if not (d and d.map) then
            -- No known spot: below every step with a spot, so an unknown distance
            -- never outranks a known one nearby.
            return 3
        end
        if not (here and here.map) then
            return 0
        end
        if NAV.fillWorld then
            NAV.fillWorld(here)
            NAV.fillWorld(d)
        end
        if here.wi and d.wi and here.wi ~= d.wi then
            return 2
        end
        if G0 and G0.sameZone then
            return G0.sameZone(here, d) and 0 or 1
        end
        return here.map == d.map and 0 or 1
    end
    for _, e in ipairs(list) do
        e.away = awayRank(e)
    end
    -- 0.2.7.40: with the optimizer engine switched on (/qm engine on), its order comes next;
    -- quests it did not rank keep today's order below the ranked ones.
    local engineOrder = QM.EngineOrder
    local engineSunk = QM.EngineSunk
    table.sort(list, function(a, b)
        local ag = guidedQid and a.qid == guidedQid
        local bg = guidedQid and b.qid == guidedQid
        if ag ~= bg then
            return ag
        end
        if engineSunk then
            local as_, bs = engineSunk[a.qid] and true or false, engineSunk[b.qid] and true or false
            if as_ ~= bs then
                return bs
            end
        end
        if engineOrder then
            local ar, br = engineOrder[a.qid], engineOrder[b.qid]
            if ar ~= br then
                if ar == nil then
                    return false
                end
                if br == nil then
                    return true
                end
                return ar < br
            end
        end
        if a.away ~= b.away then
            return a.away < b.away
        end
        if yardsOf(a) ~= yardsOf(b) then
            return yardsOf(a) < yardsOf(b)
        end
        -- 0.2.7.17: on a tie, an attunement step goes first.
        if QM.Attune and QM.Attune.isStep then
            local aa, ba = QM.Attune.isStep(a.qid), QM.Attune.isStep(b.qid)
            if aa ~= ba then
                return aa
            end
        end
        return false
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
    if f._stayPut then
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
    LS.clearSideBars(f)
end

-- 0.2.7.27: keep the panel's right edge at least LS.BAR_GAP px left of any visible
-- side action bar. Reads those frames only; never moves, hooks or writes them.
LS.SIDE_BARS = { "MultiBarRight", "MultiBarLeft", "MultiBar5", "MultiBar6", "MultiBar7" }
function LS.clearSideBars(f)
    f = f or LS.frame
    local ui = rawget(_G, "UIParent")
    if not (f and ui and f.GetRight and f.GetLeft and f.GetTop and f.GetBottom) then
        return 0
    end
    local ok, shift = pcall(function()
        local right, left, top, bottom = f:GetRight(), f:GetLeft(), f:GetTop(), f:GetBottom()
        if not (right and left and top and bottom) then
            return 0
        end
        local fs = (f.GetEffectiveScale and f:GetEffectiveScale()) or 1
        local us = (ui.GetEffectiveScale and ui:GetEffectiveScale()) or 1
        if fs <= 0 or us <= 0 then
            return 0
        end
        right, left, top, bottom = right * fs / us, left * fs / us, top * fs / us, bottom * fs / us
        local limit
        for _, name in ipairs(LS.SIDE_BARS) do
            local b = rawget(_G, name)
            if b and b.IsVisible and b:IsVisible() and b.GetLeft then
                local bl, br, bt, bb = b:GetLeft(), b:GetRight(), b:GetTop(), b:GetBottom()
                if bl and br and bt and bb then
                    local bs = (b.GetEffectiveScale and b:GetEffectiveScale()) or us
                    bl, br, bt, bb = bl * bs / us, br * bs / us, bt * bs / us, bb * bs / us
                    local overlapsY = bt > bottom and bb < top
                    -- A bar that covers the right edge, or sits just right of it.
                    if overlapsY and br > right - 40 and bl < right + LS.BAR_GAP and bl > left then
                        local want = bl - LS.BAR_GAP
                        if not limit or want < limit then
                            limit = want
                        end
                    end
                end
            end
        end
        if limit and limit < right then
            return right - limit
        end
        return 0
    end)
    if not ok or type(shift) ~= "number" or shift <= 0 then
        return 0
    end
    local pt = f.GetPoint and f:GetPoint(1)
    if type(pt) == "string" then
        -- Re-anchor with the same points, shifted left by shift (in the panel's own scale).
        local pts = {}
        for i = 1, (f.GetNumPoints and f:GetNumPoints() or 1) do
            pts[i] = { f:GetPoint(i) }
        end
        f:ClearAllPoints()
        for _, q in ipairs(pts) do
            local point, rel, relPoint, x, y = q[1], q[2], q[3], q[4] or 0, q[5] or 0
            f:SetPoint(point, rel, relPoint, x - shift, y)
        end
    end
    LS.barShift = shift
    return shift
end

local function makeRow(parent, i)
    local r = CreateFrame("Button", "QuestmeisterLodestarRow" .. i, parent)
    r:SetWidth(LS.W)
    r:SetHeight(LS.ROW_H)
    r:EnableMouse(true)
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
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
    r.div:SetPoint("TOPLEFT", r, "TOPLEFT", 0, 0)
    r.div:SetPoint("TOPRIGHT", r, "TOPRIGHT", 0, 0)
    if r.div.SetColorTexture then
        r.div:SetColorTexture(0.52941176, 0.80000000, 1.00000000, 0.16)
    end
    r.div:Hide()

    r.ring = r:CreateTexture(nil, "ARTWORK")
    r.ring:SetTexture(LS.MEDIA .. "qm-circle")
    r.disc = r:CreateTexture(nil, "ARTWORK", nil, 1)
    r.disc:SetTexture(LS.MEDIA .. "qm-circle")
    pcall(r.disc.SetVertexColor, r.disc, 0.055, 0.075, 0.095, 0.95)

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

    r.num = r:CreateFontString(nil, "OVERLAY")
    setFont(r.num, LS.ARIAL, 12)
    r.num:SetJustifyH("LEFT")
    r.num:SetTextColor(0.561, 0.663, 0.761)
    r.num:Hide()

    r.star = r:CreateFontString(nil, "OVERLAY")
    r.star:SetJustifyH("CENTER")
    pcall(r.star.SetTextColor, r.star, LS.STAR_COL[1], LS.STAR_COL[2], LS.STAR_COL[3])
    setFont(r.star, LS.ARIAL, 11) -- font before text: SetText errors on a fontless string
    r.star:SetText(NAV.STAR or "|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_1:14:14|t") -- star texture when NAV.STAR is not yet set
    r.star:Hide()

    r:SetScript("OnEnter", function(self)
        LS.hover = self
        LS.paintRowState(self)
        LS.syncWrapState()
        if GameTooltip then
            pcall(LS.tooltip, self)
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
    r:SetScript("OnClick", function(self, mouseButton)
        local e0 = self.entry
        if mouseButton == "RightButton" then
            -- 0.2.7.32: right-click opens the quest detail card.
            local T = NAV.TL
            if e0 and T and T.rightDetails then
                T.rightDetails(mouseButton, e0.row)
            end
            return
        end
        -- Plain Shift + left click picks the quest for Guide me. With a chat
        -- box open it links the quest and does not pick. Ctrl + Shift opens Suppress.
        local T = NAV.TL
        if e0 and T and T.shiftLink and T.shiftLink(mouseButton, e0.row) then
            return
        end
        if e0 and QM.GuideMe and QM.GuideMe.onRowClick(mouseButton, e0.row) then
            return
        end
        if e0 and T and T.shiftHide and T.shiftHide(mouseButton, e0.row, e0.lane ~= "turn") then
            return
        end
        if self.entry then
            LS.click(self.entry)
        end
    end)
    -- A left-drag on a row moves the wrap, so the headline can be used as
    -- a grip. A plain click still opens Three Lanes on that quest.
    if QM.allowSessionDrag then
        QM.allowSessionDrag(r, parent)
    end
    return r
end

-- 0.2.7.27: one line that never cuts a word in half. When the text is wider than
-- maxW, drop whole words from the end and close with "...".
function LS.fitText(fs, text, maxW)
    text = tostring(text or "")
    fs:SetText(text)
    if not (fs.GetStringWidth and maxW and maxW > 0) then
        return text
    end
    local ok, w = pcall(fs.GetStringWidth, fs)
    if not ok or type(w) ~= "number" or w <= maxW then
        return text
    end
    local words = {}
    for word in text:gmatch("%S+") do
        words[#words + 1] = word
    end
    while #words > 1 do
        words[#words] = nil
        local t = table.concat(words, " ") .. "..."
        fs:SetText(t)
        local ok2, w2 = pcall(fs.GetStringWidth, fs)
        if ok2 and type(w2) == "number" and w2 <= maxW then
            return t
        end
    end
    return fs:GetText()
end

-- mode "list": a 36 tall row under the hero (number, lane glyph, action, place,
-- yards). Any other mode: the one quiet line of the empty state.
local function layoutRow(r, mode)
    r._guided = nil
    r._mode = mode
    r:SetWidth(LS.W)
    if mode == "list" then
        -- 0.2.7.27: compact mockup row: small ring + arrow, lane glyph, one line, yards at right.
        r:SetHeight(LS.LIST_H)
        r.ring:SetSize(20, 20)
        r.ring:ClearAllPoints()
        r.ring:SetPoint("LEFT", r, "LEFT", 14, 0)
        r.ring:Show()
        r.disc:SetSize(17, 17)
        r.disc:ClearAllPoints()
        r.disc:SetPoint("CENTER", r.ring, "CENTER", 0, 0)
        r.disc:Show()
        r.arrow:SetSize(LS.ROW_ARROW, LS.ROW_ARROW)
        r.arrow:ClearAllPoints()
        r.arrow:SetPoint("CENTER", r.ring, "CENTER", 0, 0)
        r.arrow:Show()
        r.num:Hide()
        r.glyph:ClearAllPoints()
        r.glyph:SetPoint("LEFT", r, "LEFT", 41, 0)
        r.glyph:SetSize(11, 11)
        r.glyph:Show()
        setFont(r.line1, LS.ARIAL, 12)
        setFont(r.yards, LS.ARIAL, 12)
        r.chip:Hide()
        r.star:Hide()
        r.yards:ClearAllPoints()
        r.yards:SetPoint("RIGHT", r, "RIGHT", -12, 0)
        r.line1:ClearAllPoints()
        r.line1:SetPoint("LEFT", r, "LEFT", 58, 0)
        r.line1:SetPoint("RIGHT", r.yards, "LEFT", -8, 0)
        r.line2:Hide()
        return
    end
    r:SetHeight(LS.ROW_H)
    r.num:Hide()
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
    local picked = e and QM.GuideMe and QM.GuideMe.isPicked and QM.GuideMe.isPicked(e.qid)
    local hot = (LS.hover == r)
    local blue = QM.GuideMe and QM.GuideMe.STYLE and QM.GuideMe.STYLE.pick
    if picked and blue then
        if r.wash.SetColorTexture then
            r.wash:SetColorTexture(blue[1], blue[2], blue[3], 0.18)
        end
        r.wash:Show()
    elseif hot or selected then
        if r.wash.SetColorTexture then
            -- Lane-colour wash: stronger at the left, fading across the row.
            r.wash:SetColorTexture(cr, cg, cb, selected and 0.16 or 0.12)
        end
        r.wash:Show()
    else
        r.wash:Hide()
    end
    if selected and blue then
        if r.accent.SetColorTexture then
            r.accent:SetColorTexture(blue[1], blue[2], blue[3], 1)
        end
        r.accent:Show()
    elseif selected then
        if r.accent.SetColorTexture then
            r.accent:SetColorTexture(cr, cg, cb, 1)
        end
        r.accent:Show()
    else
        r.accent:Hide()
    end
end

-- The selection mark: a red right-pointing arrow in place of the ring icon on the
-- row (or the hero medallion) of the selected quest, the planned next step the route
-- line follows. Lodestar Dart texture (media\\SelectArrow), drawn untinted.
-- 0.2.7.36: the hero keeps its disc, drawn like a row ring (dark navy well, #87CCFF
-- rim), with a 26 px dart centred on it; a step row keeps its ring, with a 14 px
-- dart centred on it. Only the minimap arrow under the dart is hidden.
LS.SEL_ARROW = NAV.SEL_ARROW
LS.SEL_HERO = 26
LS.SEL_ROW = 14
LS.SEL_WELL = { 0x0B / 255, 0x17 / 255, 0x30 / 255 } -- #0B1730

function LS.selMarkOn(r)
    local PK = NAV.PK
    local sq = PK and PK.selectedQid and PK.selectedQid()
    local e = r and r.entry
    return sq ~= nil and e ~= nil and asNumber(e.qid) == sq
end

function LS.applySelMark(r, isHero)
    if not r then
        return
    end
    local parts = { r.arrow }
    local on = LS.selMarkOn(r) and (isHero or r._mode == "list")
    if on and not r.selMark then
        r.selMark = r:CreateTexture(nil, "OVERLAY", nil, 7)
        r.selMark:SetTexture(LS.SEL_ARROW)
        pcall(r.selMark.SetVertexColor, r.selMark, 1, 1, 1, 1)
    end
    if on then
        local anchor = isHero and r.disc or r.ring
        local size = isHero and LS.SEL_HERO or LS.SEL_ROW
        r.selMark:SetSize(size, size)
        r.selMark:ClearAllPoints()
        r.selMark:SetPoint("CENTER", anchor, "CENTER", 0, 0)
        r.selMark:Show()
        -- The arrow's own alpha follows the aim (dimmed or not); keep it for later.
        r._selArrowA = (r.arrow.GetAlpha and r.arrow:GetAlpha()) or 1
        for _, p in ipairs(parts) do
            if p then pcall(p.SetAlpha, p, 0) end
        end
        if isHero then
            LS.heroSelWell(r, true)
        end
        r._selMarked = true
    elseif r._selMarked then
        r.selMark:Hide()
        for _, p in ipairs(parts) do
            if p then pcall(p.SetAlpha, p, (p == r.arrow) and (r._selArrowA or 1) or 1) end
        end
        if isHero then
            LS.heroSelWell(r, false)
        end
        r._selMarked = nil
    end
end

-- The hero disc while it carries the dart: the row-ring look. The outer steel pill
-- becomes the thin #87CCFF rim (flat, no steel gradient), and the lane ring and the
-- well take the dark navy. Off restores the steel medallion.
function LS.heroSelWell(h, on)
    local rim = LS.ROW_RING_COL
    local well = LS.SEL_WELL
    if on then
        if h.pill then
            pcall(h.pill.SetVertexColor, h.pill, rim[1], rim[2], rim[3], 1)
            if h.pill.SetGradientAlpha then
                pcall(h.pill.SetGradientAlpha, h.pill, "VERTICAL", 1, 1, 1, 1, 1, 1, 1, 1)
            elseif h.pill.SetGradient and CreateColor then
                pcall(h.pill.SetGradient, h.pill, "VERTICAL", CreateColor(1, 1, 1, 1), CreateColor(1, 1, 1, 1))
            end
        end
        if h.laneRing then pcall(h.laneRing.SetVertexColor, h.laneRing, well[1], well[2], well[3], 1) end
        if h.disc then pcall(h.disc.SetVertexColor, h.disc, well[1], well[2], well[3], 0.95) end
    else
        if h.pill then
            pcall(h.pill.SetVertexColor, h.pill, 0.50, 0.55, 0.62, 1)
            if h.pill.SetGradientAlpha then
                pcall(h.pill.SetGradientAlpha, h.pill, "VERTICAL", 0.36, 0.40, 0.46, 1, 0.66, 0.72, 0.80, 1)
            elseif h.pill.SetGradient and CreateColor then
                pcall(h.pill.SetGradient, h.pill, "VERTICAL", CreateColor(0.36, 0.40, 0.46, 1), CreateColor(0.66, 0.72, 0.80, 1))
            end
        end
        if h.laneRing then pcall(h.laneRing.SetVertexColor, h.laneRing, 0.60, 0.64, 0.69, 0.9) end
        if h.disc then pcall(h.disc.SetVertexColor, h.disc, 0.055, 0.075, 0.095, 0.95) end
    end
end

function LS.applySelMarks()
    for _, r in ipairs(LS.rows or {}) do
        LS.applySelMark(r, false)
    end
    if LS.hero then
        LS.applySelMark(LS.hero, true)
    end
end

function LS.questNote(e)
    local N = QM.QuestNotes
    if not (N and type(e) == "table" and N.Has(e.qid)) then
        return nil
    end
    return N.Get(e.qid, e.lane, e.dest, e.row)
end

function LS.tooltip(self)
    local help = "Click: make this the current objective · Right-click: details · Shift-click: pick · Ctrl-Shift-click: hide"
    local note = LS.questNote(self and self.entry)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    if note then
        GameTooltip:SetText(tostring(self.entry.title or ""), 1, 1, 1, 1, true)
        GameTooltip:AddLine(note.text, 1, 1, 1, true)
        if note.detail then
            GameTooltip:AddLine(note.detail, 0.8, 0.8, 0.8, true)
        end
        GameTooltip:AddLine(help, 0.8, 0.8, 0.8, true)
    else
        GameTooltip:SetText(help, 1, 1, 1)
    end
    GameTooltip:Show()
end

function LS.paintEntry(r, entry, mode, showDiv, number)
    r.entry = entry
    layoutRow(r, mode)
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
    if mode == "list" then
        -- 0.2.7.27: mockup rows have steel rings and pale arrows; only the verb is coloured.
        -- 0.2.7.29: row rings are thin #87CCFF, matching the rim; the hero ring stays steel.
        pcall(r.ring.SetVertexColor, r.ring, LS.ROW_RING_COL[1], LS.ROW_RING_COL[2], LS.ROW_RING_COL[3], 1)
        pcall(r.arrow.SetVertexColor, r.arrow, LS.ROW_ARROW_COL[1], LS.ROW_ARROW_COL[2], LS.ROW_ARROW_COL[3], 1)
        -- 0.2.7.29: full strength, no desaturation.
        pcall(r.arrow.SetAlpha, r.arrow, 1)
        if r.arrow.SetDesaturated then pcall(r.arrow.SetDesaturated, r.arrow, false) end
    else
        pcall(r.ring.SetVertexColor, r.ring, cr, cg, cb, 1)
        pcall(r.arrow.SetVertexColor, r.arrow, cr, cg, cb, 1)
    end
    r.glyph:SetTexture(LS.MEDIA .. L.glyph)
    pcall(r.glyph.SetVertexColor, r.glyph, cr, cg, cb, 1)
    r.glyph:Show()
    local here = NAV.playerPos and NAV.playerPos()
    if mode == "list" then
        local Hh = QM.Hero
        local place = Hh.placeName(entry)
        local action, role = Hh.action(entry, place)
        if entry.elite then
            action = action .. LS.ELITE
        end
        r.num:SetText(tostring(number or ""))
        -- 0.2.7.27: mockup rows: the verb in the lane colour, the quest name light.
        local verb, rest
        local vr, vg, vb = cr, cg, cb
        if entry.lane == "pick" or entry.lane == "turn" then
            verb, rest = action:match("^(%a+ %a+) (.+)$")
        else
            -- 0.2.7.28: objective rows colour their verb too (Kill, Collect, Use, Talk to, ...),
            -- in the questing cyan #87CCFF.
            verb, rest = action:match("^(Talk to) (.+)$")
            if not verb then
                verb, rest = action:match("^(Stay with) (.+)$")
            end
            if not verb then
                verb, rest = action:match("^(%a+) (.+)$")
            end
            vr, vg, vb = 0.529, 0.800, 1.000
            -- The objective name can already start with the verb ("Kill Bluegill Murloc").
            if verb and rest and rest:sub(1, #verb + 1):lower() == (verb .. " "):lower() then
                rest = rest:sub(#verb + 2)
            end
        end
        if verb then
            action = ("|cff%02x%02x%02x%s|r |cffdfe3e8%s|r"):format(
                math.floor(vr * 255 + 0.5), math.floor(vg * 255 + 0.5), math.floor(vb * 255 + 0.5), verb, rest)
        end
        LS.fitText(r.line1, action, LS.W - 58 - 62)
        pcall(r.line1.SetTextColor, r.line1, 0.875, 0.890, 0.910) -- #DFE3E8
        if entry.lane == "quest" then
            r.glyph:Hide() -- the questing glyph is a half disc; the mockup rows show ! or a check
        end
    else
        local title = entry.title or ""
        if entry.elite then
            title = title .. LS.ELITE
        end
        r.line1:SetText((entry.verb and (entry.verb .. " ") or "") .. title)
        pcall(r.line1.SetTextColor, r.line1, cr, cg, cb)
    end
    r.yards:SetText(yardsText(entry, here))
    pcall(r.yards.SetTextColor, r.yards, 0.765, 0.792, 0.824) -- #C3CAD2
    r.star:Hide()
    r:Show()
    LS.paintRowState(r)
    LS.applySelMark(r, false)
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
    if LS.softGlow then
        LS.softGlow(f)
    end
end

-- ------------------------------------------------------------------ ticker (never OnUpdate)
function LS.cancelTicker()
    if QM.RoadRoute then
        QM.RoadRoute.watch(false)
    end
    if LS.ticker then
        LS.ticker:Cancel()
        LS.ticker = nil
    end
end

-- The hero's target: the top entry, when it has a spot to point at.
function LS.hasTarget()
    local e = LS.entries and LS.entries[1]
    return (e and e.dest) and true or false
end

function LS.aimAll()
    for _, r in ipairs(LS.rows or {}) do
        if r:IsShown() and r.entry then
            r.yards:SetText(yardsText(r.entry, here))
            -- 0.2.7.27: the small row arrow points at that row's spot.
            if r._mode == "list" and here and r.entry.dest then
                local L = LS.LANE[r.entry.lane] or LS.LANE.quest
                LS.aimTexture(r.arrow, here, r.entry.dest, playerFacing(), r._mode == "list" and LS.ROW_ARROW_COL or L.rgb)
                pcall(r.arrow.SetAlpha, r.arrow, 1)
            end
        end
    end
    local here = NAV.playerPos and NAV.playerPos()
    local e, info = LS.heroEntry, LS.heroInfo
    if LS.hero and LS.hero:IsShown() and e and info then
        local Hh = QM.Hero
        -- An escort starts when the player stands at its giver.
        if here and e.dest and NAV.yards and Hh.isEscort(e.row, Hh.objective(e.row)) then
            Hh.noteEscort(e.qid, NAV.yards(here, e.dest))
            local text = Hh.action(e, info.where)
            if text ~= info.action then
                info.action = text
                if not LS.wasFlying then
                    LS.fitHeroTitle(text, e)
                end
            end
        end
        LS.paintHeroLine2(here)
        LS.aimHero(here)
    end
    LS.applySelMarks() -- after the aim, which sets the arrows' alpha
end

function LS.startTicker()
    if LS.ticker or not (C_Timer and C_Timer.NewTicker) or not LS.hasTarget() then
        return
    end
    if QM.RoadRoute then
        QM.RoadRoute.watch(true)
    end
    LS.ticker = C_Timer.NewTicker(LS.TICK, function()
        if not (LS.frame and LS.frame:IsShown()) or not LS.hasTarget() then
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
    if f._stayPut then
        return f
    end
    f:ClearAllPoints()
    f:SetPoint("TOPRIGHT", LS.frame, "TOPLEFT", LS.LANES_GAP, 0)
    return f
end

-- Lanes:Select(questId). The real entry is NAV.TL.Select.
function LS.click(entry)
    if not entry or not entry.qid then
        return
    end
    -- In picker mode the chosen quest follows the selection (PK.setSelection), so a
    -- quest with no location does not take the top slot from the routed one.
    if not (NAV.on("pickerMode") and NAV.PK and NAV.PK.Open) then
        LS.chosen = entry.qid
    end
    LS.placeLanes()
    local T = NAV.TL
    if T and T.Select then
        T.Select(entry.qid, entry.row, entry.lane)
    elseif T and T.markSelected then
        -- Fall back: paint the selection, then the existing click path.
        local f = T.ensure and T.ensure() or T.frame
        -- Do not force the main list open; the route bar is the always-on control.
        if f and f:IsShown() then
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
    if NAV.Bar and NAV.Bar.anchor then
        pcall(NAV.Bar.anchor)
    end
end

function LS.onLanesOpened()
    LS.syncWrapState()
    for _, r in ipairs(LS.rows or {}) do
        LS.paintRowState(r)
    end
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

-- ------------------------------------------------------------------ hero (0.2.7.18)
LS.HERO_BLUE = { 0.529, 0.800, 1.000 }   -- #87CCFF
LS.MOCK_TEXT = { 0.949, 0.929, 0.886 }   -- #F2EDE2
LS.MOCK_PLACE = { 0.604, 0.643, 0.686 }  -- #9AA4AF
LS.HERO_TEXT = { 0.910, 0.957, 1.000 }   -- #E8F4FF
LS.HERO_WHY = { 0.561, 0.663, 0.761 }    -- #8FA9C2
LS.HERO_NO_TARGET_ALPHA = 0.4            -- 0.2.7.31: hero arrow with no target, shown dimmed
LS.HERO_DIM_ALPHA = 0.6                  -- arrow when the straight line is flagged

local function heroFs(h, path, size, col)
    local fs = h:CreateFontString(nil, "OVERLAY")
    setFont(fs, path, size)
    fs:SetJustifyH("LEFT")
    fs:SetJustifyV("TOP")
    pcall(fs.SetWordWrap, fs, true)
    pcall(fs.SetTextColor, fs, col[1], col[2], col[3])
    shadow(fs)
    return fs
end

local function makeHero(f)
    local h = CreateFrame("Button", "QuestmeisterLodestarHero", f)
    local pad, a = LS.HERO_PAD, LS.HERO_ARROW
    h:SetWidth(LS.W)
    h:SetHeight(LS.TOP_H)
    h:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    h:EnableMouse(true)
    h:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    -- 0.2.7.27: approved mockup medallion; the arrow keeps the lane colour
    -- (pale violet for questing), as the mockup README says.
    local d = LS.HERO_DISC
    h.disc = h:CreateTexture(nil, "BORDER")
    h.disc:SetTexture(LS.MEDIA .. "qm-circle")
    h.disc:SetSize(d - 5, d - 5)
    h.disc:SetPoint("LEFT", h, "LEFT", LS.HERO_PAD + 2, 0)
    pcall(h.disc.SetVertexColor, h.disc, 0.055, 0.075, 0.095, 0.95)
    -- 0.2.7.27: the mockup medallion is a steel ring (light grey at the top, dark at
    -- the bottom) with a thin lane-colour ring inside it, around the dark well.
    h.pill = h:CreateTexture(nil, "BACKGROUND")
    h.pill:SetTexture(LS.MEDIA .. "qm-circle")
    h.pill:SetSize(d, d)
    h.pill:SetPoint("CENTER", h.disc, "CENTER", 0, 0)
    -- 0.2.7.27: mockup ring is thinner, dimmer steel
    pcall(h.pill.SetVertexColor, h.pill, 0.50, 0.55, 0.62, 1)
    if h.pill.SetGradientAlpha then
        pcall(h.pill.SetGradientAlpha, h.pill, "VERTICAL", 0.36, 0.40, 0.46, 1, 0.66, 0.72, 0.80, 1)
    elseif h.pill.SetGradient and CreateColor then
        pcall(h.pill.SetGradient, h.pill, "VERTICAL", CreateColor(0.36, 0.40, 0.46, 1), CreateColor(0.66, 0.72, 0.80, 1))
    end
    h.laneRing = h:CreateTexture(nil, "BACKGROUND")
    h.laneRing:SetTexture(LS.MEDIA .. "qm-circle")
    h.laneRing:SetSize(d - 3, d - 3)
    h.laneRing:SetPoint("CENTER", h.disc, "CENTER", 0, 0)
    pcall(h.pill.SetDrawLayer, h.pill, "BACKGROUND", 1)
    pcall(h.laneRing.SetDrawLayer, h.laneRing, "BACKGROUND", 2)
    pcall(h.disc.SetDrawLayer, h.disc, "BACKGROUND", 3)
    h.arrow = h:CreateTexture(nil, "OVERLAY")
    h.arrow:SetTexture("Interface\\Minimap\\MinimapArrow") -- 0.2.7.28: escaped backslashes; the old string lost them and the arrow had no texture
    h.arrow:SetSize(a, a)
    h.arrow:SetPoint("CENTER", h.disc, "CENTER", 0, 0)
    pcall(h.arrow.SetVertexColor, h.arrow, LS.MOCK_PALE[1], LS.MOCK_PALE[2], LS.MOCK_PALE[3], 1)
    local x = LS.HERO_TEXT_X
    local w = LS.W - x - 9
    h.line1 = heroFs(h, LS.FRIZ, 13, LS.MOCK_TEXT)
    pcall(h.line1.SetWordWrap, h.line1, false)
    h.line1:SetPoint("TOPLEFT", h, "TOPLEFT", x, -11)
    h.elite = h:CreateFontString(nil, "OVERLAY")
    setFont(h.elite, LS.ARIAL, 13)
    h.elite:SetText("+")
    pcall(h.elite.SetTextColor, h.elite, 1.0, 0.541, 0.239) -- #FF8A3D
    shadow(h.elite)
    h.elite:Hide()
    h.star = h:CreateFontString(nil, "OVERLAY")
    setFont(h.star, LS.ARIAL, 11)
    h.star:SetText(LS.MOCK_STAR)
    pcall(h.star.SetTextColor, h.star, LS.STAR_COL[1], LS.STAR_COL[2], LS.STAR_COL[3])
    h.star:Hide()
    h.line2 = heroFs(h, LS.ARIAL, 12, LS.MOCK_PLACE)
    pcall(h.line2.SetWordWrap, h.line2, false)
    h.line2:SetPoint("TOPLEFT", h, "TOPLEFT", x, -30)
    h.chipGlyph = h:CreateTexture(nil, "OVERLAY")
    h.chipGlyph:SetSize(9, 9)
    h.chipGlyph:SetPoint("RIGHT", h.chip, "LEFT", -3, 0)
    h.chip = h:CreateFontString(nil, "OVERLAY")
    setFont(h.chip, LS.ARIAL, 9)
    h.chip:SetJustifyH("RIGHT")
    h.chip:SetPoint("RIGHT", h.line2, "RIGHT", 0, 0)
    -- 0.2.7.30: the hero lane chip is gone, so line 2 runs to 6 px from the right edge.
    h.chip:Hide()
    h.chipGlyph:Hide()
    h.line2:SetPoint("RIGHT", h, "RIGHT", -LS.LINE2_RIGHT, 0)
    shadow(h.chip)
    -- line 3 (the why line) is kept for callers but never shown in the mockup layout.
    h.line3 = heroFs(h, LS.ARIAL, 11, LS.HERO_WHY)
    h.line3:SetWidth(w)
    h.line3:SetPoint("TOPLEFT", h.line2, "BOTTOMLEFT", 0, -3)
    h.line3:Hide()
    h._textW = w
    h:SetScript("OnEnter", function(self)
        LS.hover = self
        LS.syncWrapState()
        if GameTooltip then
            pcall(LS.tooltip, self)
        end
    end)
    h:SetScript("OnLeave", function(self)
        if LS.hover == self then
            LS.hover = nil
        end
        LS.syncWrapState()
        if GameTooltip and GameTooltip.Hide then
            GameTooltip:Hide()
        end
    end)
    h:SetScript("OnClick", function(self, mouseButton)
        local e = self.entry
        if not e then
            return
        end
        if mouseButton == "RightButton" then
            -- 0.2.7.32: right-click opens the quest detail card.
            local T = NAV.TL
            if e.row and T and T.rightDetails then
                T.rightDetails(mouseButton, e.row)
            end
            return
        end
        local T = NAV.TL
        if T and T.shiftLink and T.shiftLink(mouseButton, e.row) then
            return
        end
        if QM.GuideMe and QM.GuideMe.onRowClick(mouseButton, e.row) then
            return
        end
        if T and T.shiftHide and T.shiftHide(mouseButton, e.row, e.lane ~= "turn") then
            return
        end
        LS.click(e)
    end)
    if QM.allowSessionDrag then
        QM.allowSessionDrag(h, f)
    end
    h:Hide()
    return h
end

local zoneCount
local function turnGroupSize(e)
    local TG = QM.TurnGroups
    if not (TG and TG.place and QM.readLiveQuestLog) then
        return 1
    end
    if not zoneCount then
        zoneCount = {}
        local ok, rows = pcall(QM.readLiveQuestLog)
        if ok and type(rows) == "table" then
            for _, row in ipairs(rows) do
                if QM.questReadyForTurnIn and QM.questReadyForTurnIn(row) then
                    local okp, p = pcall(TG.place, row, nil)
                    local z = okp and type(p) == "table" and p.zone
                    if z then
                        zoneCount[z] = (zoneCount[z] or 0) + 1
                    end
                end
            end
        end
    end
    local okp, p = pcall(TG.place, e.row or {}, nil)
    return okp and type(p) == "table" and zoneCount[p.zone] or 1
end

function LS.heroContext()
    zoneCount = nil
    local nearest, best
    for _, e in ipairs(LS.entries or {}) do
        if type(e.yards) == "number" and (not best or e.yards < best) then
            nearest, best = e.qid, e.yards
        end
    end
    return { chosen = LS.chosen, nearest = nearest, turnGroupSize = turnGroupSize }
end

-- 0.2.7.31: hero title width: from the title start to 6 px from the right edge, less the
-- room taken by the orange + and the gold star when they are shown.
function LS.heroTitleMaxW(e)
    local reserve = 0
    if e and e.elite then reserve = reserve + 12 end
    if e and e.starred then reserve = reserve + 16 end
    return LS.W - LS.HERO_TEXT_X - 6 - reserve
end

function LS.fitHeroTitle(text, e)
    local h = LS.hero
    if not (h and h.line1) then
        return
    end
    LS.fitLine2Chars(h.line1, text or "", LS.heroTitleMaxW(e or LS.heroEntry))
end

-- 0.2.7.25: while on a taxi flight, line 1 says where the flight goes and line 2 is the
-- dim "Then:" step after landing. Returns true while flying.
function LS.paintFlying(here)
    local h, e, info = LS.hero, LS.heroEntry, LS.heroInfo
    local RR = QM.RoadRoute
    if not (h and e and info and RR and RR.checkFlight) then
        return false
    end
    local changed = RR.checkFlight(e, here)
    if not RR.flying() then
        if LS.wasFlying then
            LS.wasFlying = false
            LS.fitHeroTitle(info.action, e)
            h.arrow:Show()
            h.line3:Hide() -- 0.2.7.27: the why line is not in the mockup
        end
        return false
    end
    LS.wasFlying = true
    local place = info.where
    local view = RR.flightView(e, here, info.next, info.action, place)
    if view then
        -- 0.2.7.31: both flight lines are cut to the inner width on every refresh,
        -- the countdown ticks too.
        LS.fitHeroTitle(view.line1, e)
        h.line2:SetText(view.line2)
        pcall(h.line2.SetTextColor, h.line2, LS.MUTE[1], LS.MUTE[2], LS.MUTE[3])
        LS.fitHeroLine2()
    end
    h.line3:Hide()
    if LS.thenFs then
        LS.thenFs:Hide()
    end
    return true
end

function LS.paintHeroLine2(here)
    local h, e, info = LS.hero, LS.heroEntry, LS.heroInfo
    if not (h and e and info) then
        return
    end
    if LS.paintFlying(here) then
        return
    end
    local leg = flightLegText(e)
    local RR = QM.RoadRoute
    if RR and RR.describe then
        -- 0.2.7.20: the route tag and numbers follow the road route, when there is one.
        local Hh = QM.Hero
        info.mode = Hh.routeMode(e)
        local okd, R = pcall(RR.describe, e, here)
        info.route = okd and R or nil
        local sig = tostring(info.mode) .. ":" .. tostring(info.route and info.route.saferSecs)
        if sig ~= info.routeSig then
            info.routeSig = sig
            info.why = Hh.why(e, LS.heroCtx or {})
            h.line3:SetText(info.why)
        end
    end
    local line2 = QM.Hero.line2(info, here, leg)
    local note = LS.questNote(e)
    -- Flight legs keep their flight directions; the tooltip still has the note.
    if note and not leg and not (info.route and info.route.flightText) then
        local dist = line2:match("^(|cff%x%x%x%x%x%x%x%x.-|r)")
        local maxW = LS.W - LS.HERO_TEXT_X - LS.LINE2_RIGHT
        local chosen = nil
        for _, variant in ipairs(note.compact or { note.text }) do
            local candidate = (dist and (dist .. "  ") or "") .. "|cff9aa4af" .. variant .. "|r"
            h.line2:SetText(candidate)
            local okw, w = pcall(h.line2.GetStringWidth, h.line2)
            if not okw or type(w) ~= "number" or w <= maxW then
                chosen = candidate
                break
            end
        end
        if chosen then
            line2 = chosen
        else
            -- No variant fits: keep the distance; the tooltip has the full note.
            line2 = dist or line2
        end
    end
    h.line2:SetText(line2)
    pcall(h.line2.SetTextColor, h.line2, LS.MUTE[1], LS.MUTE[2], LS.MUTE[3])
    -- 0.2.7.28: the live update rewrites line 2, so trim it here too; otherwise the place
    -- text runs under the lane chip.
    LS.fitHeroLine2()
end

-- 0.2.7.28: line 2 ends at least LS.CHIP_GAP px before the left edge of the lane chip
-- (its glyph, which sits left of the chip word).
-- 0.2.7.30: no hero lane chip; line 2 ends LS.LINE2_RIGHT px from the panel's right edge.
LS.CHIP_GAP = 6
LS.LINE2_RIGHT = 6
function LS.fitHeroLine2()
    local h = LS.hero
    if not (h and h.line2 and h.line2.GetText) then
        return
    end
    local text = h.line2:GetText() or ""
    -- 0.2.7.30: the full width of line 2, up to 6 px from the right edge.
    local maxW = LS.W - LS.HERO_TEXT_X - LS.LINE2_RIGHT
    LS.fitLine2Chars(h.line2, text, maxW)
end

-- 0.2.7.29: line 2 keeps as much of its text as fits. It is cut only when the real
-- FontString width (GetStringWidth, word wrap off) passes maxW, and then character by
-- character from the end, closing with "...", so the place name uses all the room up to
-- the gap before the chip glyph. Colour codes are kept whole and closed with |r.
function LS.fitLine2Chars(fs, text, maxW)
    text = tostring(text or "")
    fs:SetText(text)
    pcall(fs.SetWordWrap, fs, false)
    if not (fs.GetStringWidth and maxW and maxW > 0) then
        return text
    end
    local ok, w = pcall(fs.GetStringWidth, fs)
    if not ok or type(w) ~= "number" or w <= maxW then
        return text
    end
    -- Split into colour codes and visible characters (UTF-8 sequences stay whole).
    local parts, i, n = {}, 1, #text
    while i <= n do
        local c = text:sub(i, i)
        if text:sub(i, i + 1) == "|c" and n >= i + 9 then
            parts[#parts + 1] = { code = text:sub(i, i + 9) }
            i = i + 10
        elseif text:sub(i, i + 1) == "|r" then
            parts[#parts + 1] = { code = "|r" }
            i = i + 2
        else
            local b = c:byte()
            local len = (b >= 240 and 4) or (b >= 224 and 3) or (b >= 192 and 2) or 1
            parts[#parts + 1] = { ch = text:sub(i, i + len - 1) }
            i = i + len
        end
    end
    local visible = {}
    for k = 1, #parts do
        if parts[k].ch then visible[#visible + 1] = k end
    end
    for keep = #visible - 1, 0, -1 do
        local last = keep > 0 and visible[keep] or 0
        local out, open = {}, false
        for k = 1, last do
            local p = parts[k]
            if p.code then
                out[#out + 1] = p.code
                open = p.code ~= "|r"
            else
                out[#out + 1] = p.ch
            end
        end
        local t = table.concat(out):gsub("%s+$", "") .. "..."
        if open then t = t .. "|r" end
        fs:SetText(t)
        local ok2, w2 = pcall(fs.GetStringWidth, fs)
        if ok2 and type(w2) == "number" and w2 <= maxW then
            return t
        end
    end
    return fs:GetText()
end

-- Point the arrow at the target (straight line from the player) and dim it when
-- the terrain gate flags that line.
function LS.aimHero(here)
    local h, e, info = LS.hero, LS.heroEntry, LS.heroInfo
    if not (h and e and info) then
        return
    end
    -- 0.2.7.31: the hero arrow is never hidden while the panel shows.
    h.arrow:Show()
    h.arrow:SetSize(LS.HERO_ARROW, LS.HERO_ARROW)
    if QM.RoadRoute and QM.RoadRoute.flying and QM.RoadRoute.flying() then
        -- In flight: point at the flight destination, or the next objective when the
        -- destination is not known; dimmed only when there is no target at all.
        local RR = QM.RoadRoute
        local aim = RR.flightDestPoint and RR.flightDestPoint() or nil
        aim = aim or e.dest
        if here and aim then
            LS.aimTexture(h.arrow, here, aim, playerFacing(), LS.MOCK_PALE)
            pcall(h.arrow.SetAlpha, h.arrow, 1)
            h.dimmed = false
        else
            pcall(h.arrow.SetVertexColor, h.arrow, LS.MOCK_PALE[1], LS.MOCK_PALE[2], LS.MOCK_PALE[3], 1)
            pcall(h.arrow.SetAlpha, h.arrow, LS.HERO_NO_TARGET_ALPHA)
            h.dimmed = true
        end
        return
    end
    local dim = false
    if here and e.dest then
        -- 0.2.7.20: on a road route the arrow points at the next node and stays bright.
        local aim = e.dest
        local RR = QM.RoadRoute
        if RR and RR.advance then
            RR.advance(e, here)
            aim = RR.aimPoint(e, here) or e.dest
        end
        local L = LS.LANE[e.lane] or LS.LANE.quest
        LS.aimTexture(h.arrow, here, aim, playerFacing(), LS.MOCK_PALE)
        if info.mode == "straight" then
            -- No road route: dim when the straight line is flagged or on another map.
            dim = QM.Hero.flagged(here, e.dest, e.qid) or (here.map ~= e.dest.map) or false
        end
    end
    -- 0.2.7.19: a turn-in or pick-up whose NPC spot is unknown dims the arrow too.
    if QM.Hero.whoUnknown and QM.Hero.whoUnknown(info, here) then
        dim = true
    end
    -- 0.2.7.27: a quest step with no known spot dims the arrow too.
    if not e.dest or (QM.Hero.questUnknown and QM.Hero.questUnknown(info, here)) then
        dim = true
    end
    local alpha = dim and LS.HERO_DIM_ALPHA or 1
    if not e.dest then
        -- 0.2.7.31: no target at all: shown, dimmed to 0.4.
        alpha = LS.HERO_NO_TARGET_ALPHA
    end
    pcall(h.arrow.SetAlpha, h.arrow, alpha)
    h.dimmed = dim
end

local function textHeight(fs, default)
    local v = fs.GetStringHeight and fs:GetStringHeight()
    if type(v) ~= "number" or v <= 0 then
        return default
    end
    return v
end

function LS.paintHero(e, nextE, here)
    local h = LS.hero
    LS.heroCtx = LS.heroContext()
    local info = QM.Hero.build(e, nextE, here, LS.heroCtx)
    LS.heroEntry, LS.heroInfo = e, info
    h.entry = e
    h.line3:SetText(info.why or "")
    h.line3:Hide()
    LS.paintHeroLine2(here)
    local L = LS.LANE[e.lane] or LS.LANE.quest
    local rgb = L.rgb -- kept for callers of the lane colour
    pcall(h.laneRing.SetVertexColor, h.laneRing, 0.60, 0.64, 0.69, 0.9) -- thin steel inner ring, not lane colour
    h.pillGreen = (info.role == "turn") and true or false
    -- 0.2.7.30: no lane chip (word or glyph) at the right of line 2; keep both hidden.
    h.chip:Hide()
    h.chipGlyph:Hide()
    -- Title: one line, 13 px, with the orange + (elite) and gold star (top pick) after it.
    local reserve = 0
    if e.elite then reserve = reserve + 12 end
    if e.starred then reserve = reserve + 16 end
    -- 0.2.7.31: the title is cut by characters with "..." at 6 px from the right edge.
    if LS.wasFlying and QM.RoadRoute and QM.RoadRoute.flying and QM.RoadRoute.flying() then
        local view = QM.RoadRoute.flightView and QM.RoadRoute.flightView(e, here, info.next, info.action, info.where)
        LS.fitHeroTitle(view and view.line1 or h.line1:GetText(), e)
    else
        LS.fitHeroTitle(info.action, e)
    end
    pcall(h.line1.SetTextColor, h.line1, LS.MOCK_TEXT[1], LS.MOCK_TEXT[2], LS.MOCK_TEXT[3])
    local tw = (h.line1.GetStringWidth and h.line1:GetStringWidth()) or 0
    local mx = LS.HERO_TEXT_X + tw + 4
    h.elite:ClearAllPoints()
    h.star:ClearAllPoints()
    if e.elite then
        h.elite:SetPoint("LEFT", h, "TOPLEFT", mx, -18)
        h.elite:Show()
        mx = mx + 10
    else
        h.elite:Hide()
    end
    if e.starred then
        h.star:SetPoint("LEFT", h, "TOPLEFT", mx, -18)
        h.star:Show()
    else
        h.star:Hide()
    end
    LS.fitHeroLine2()
    LS.heroH = LS.TOP_H
    h:SetHeight(LS.heroH)
    h:Show()
    LS.aimHero(here)
    LS.applySelMark(h, true)
    return info
end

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
        if not LS.hero then
            LS.hero = makeHero(LS.frame)
        end
        LS.ensureToggle(LS.frame)
        return LS.frame
    end
    local f = CreateFrame("Frame", "QuestmeisterLodestar", UIParent)
    if QM.scaleFrame then
        QM.scaleFrame(f)
    end
    f:SetWidth(LS.W)
    f:SetHeight(LS.TOP_H)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:Hide()
    if QM.allowSessionDrag then
        QM.allowSessionDrag(f)
    end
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
    LS.hero = makeHero(f)
    f:SetScript("OnShow", function()
        LS.startTicker()
        if NAV.Bar and NAV.Bar.anchor then
            pcall(NAV.Bar.anchor)
        end
    end)
    f:SetScript("OnHide", function()
        LS.cancelTicker()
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
        if QM.RoadRoute and (ev == "PLAYER_ENTERING_WORLD" or ev == "ZONE_CHANGED_NEW_AREA") then
            QM.RoadRoute.invalidate()
        end
        LS.queueRebuild(ev)
    end)
    LS.ensureToggle(f)
    return f
end

function LS.paint(entries)
    local f = LS.ensure()
    if not rowsReady() then
        return
    end
    entries = entries or LS.entries or {}
    LS.entries = entries
    local n = #entries
    local here = NAV.playerPos and NAV.playerPos()
    local h = 0
    if n == 0 then
        h = LS.ROW_H
        LS.heroEntry, LS.heroInfo, LS.heroH = nil, nil, nil
        LS.hero:Hide()
        if LS.thenFs then
            LS.thenFs:Hide()
        end
        -- Empty state: one quiet line so the wrap still has a body.
        local r = LS.rows[1]
        r.entry = nil
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
        layoutRow(r, nil)
        r.div:Hide()
        r.glyph:Hide()
        r.ring:Hide()
        r.disc:Hide()
        r.arrow:Hide()
        r.star:Hide()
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
        LS.paintHero(entries[1], entries[2], here)
        local y = LS.heroH
        if not LS.thenFs then
            local t = f:CreateFontString(nil, "OVERLAY")
            setFont(t, LS.ARIAL, 11)
            t:SetJustifyH("LEFT")
            t:SetJustifyV("MIDDLE")
            pcall(t.SetWordWrap, t, false)
            pcall(t.SetTextColor, t, LS.HERO_WHY[1], LS.HERO_WHY[2], LS.HERO_WHY[3])
            shadow(t)
            LS.thenFs = t
        end
        -- 0.2.7.27: faint 1 px divider between the hero and the list.
        if not LS.heroDiv then
            local dv = f:CreateTexture(nil, "ARTWORK")
            dv:SetHeight(1)
            dv:SetColorTexture(0.529, 0.800, 1.0, 0.16)
            LS.heroDiv = dv
        end
        LS.heroDiv:ClearAllPoints()
        LS.heroDiv:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -LS.heroH)
        LS.heroDiv:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, -LS.heroH)
        if n > 1 then LS.heroDiv:Show() else LS.heroDiv:Hide() end
        -- Light band under the list rows.
        if not LS.listBand then
            local bd = f:CreateTexture(nil, "BACKGROUND", nil, 2)
            bd:SetColorTexture(0.529, 0.800, 1.0, 0.05)
            LS.listBand = bd
        end
        LS.listBand:ClearAllPoints()
        LS.listBand:SetPoint("TOPLEFT", f, "TOPLEFT", 3, -LS.heroH)
        LS.listBand:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -3, 3)
        if n > 1 then LS.listBand:Show() else LS.listBand:Hide() end
        -- 0.2.7.27: the mockup has no Then line; the list rows are the next steps.
        if LS.thenFs then
            LS.thenFs:SetText("")
            LS.thenFs:Hide()
        end
        local first = 2
        for i = 1, 4 do
            local r = LS.rows[i]
            local e = entries[i + first - 1]
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -y)
            if e then
                LS.paintEntry(r, e, "list", i > 1, i + first - 1)
                y = y + r:GetHeight()
            else
                r.entry = nil
                r:Hide()
            end
        end
        h = y
    end
    h = h + (LS.BOTTOM_PAD or 0)
    f:SetHeight(h)
    f:SetWidth(LS.W)
    LS.applyHeaderBand(f)
    LS.singleRim(f)
    LS.ensureToggle(f)
    LS.syncWrapState()
    if not LS.hasTarget() then
        LS.cancelTicker()
    elseif f:IsShown() then
        LS.startTicker()
    end
    LS.aimAll()
    return f
end

-- 0.2.7.27: the approved mockup frame is one clean rim with an even glow. The shared
-- rim art also draws a 1 px inner light line, separated from the rim by a dark gap,
-- which reads as a doubled edge. Trimming the pieces with texture coordinates cut the
-- rounded corners away and left straight strips, so the Lodestar rim pieces use
-- media/neon-rim-single.tga instead: the same rim art with only the inner light line
-- removed, drawn with the shared 9-slice coordinates and anchors. All four edges and
-- corners then come from the same art and join cleanly. Other frames keep the shared
-- chrome unchanged.
LS.RIM_SINGLE = LS.MEDIA .. "neon-rim-single"

function LS.singleRim(f)
    local neo = QM.NeonInfo and QM.NeonInfo(f)
    if not neo or type(neo.rim) ~= "table" then
        return
    end
    if not neo._singleRim then
        neo._singleRim = true
        -- piece order: TL, T, TR, L, R, BL, B, BR
        local u = { 0, 32 / 128, 68 / 128, 100 / 128 }
        local cells = { { 1, 1 }, { 1, 2 }, { 1, 3 }, { 2, 1 }, { 2, 3 }, { 3, 1 }, { 3, 2 }, { 3, 3 } }
        local o, l = 5, 16
        -- same placement as the shared chrome 9-slice: outset 5, 16 px corners
        local xe = { { "LEFT", -o }, { "LEFT", l - o }, { "RIGHT", o - l }, { "RIGHT", o } }
        local ye = { { "TOP", o }, { "TOP", o - l }, { "BOTTOM", l - o }, { "BOTTOM", -o } }
        for n, rc in ipairs(cells) do
            local row, col = rc[1], rc[2]
            local tx = neo.rim[n]
            if tx then
                pcall(tx.SetTexture, tx, LS.RIM_SINGLE)
                pcall(tx.SetTexCoord, tx, u[col], u[col + 1], u[row], u[row + 1])
                tx:ClearAllPoints()
                local x0, x1, y0, y1 = xe[col], xe[col + 1], ye[row], ye[row + 1]
                tx:SetPoint("TOPLEFT", f, y0[1] .. x0[1], x0[2], y0[2])
                tx:SetPoint("BOTTOMRIGHT", f, y1[1] .. x1[1], x1[2], y1[2])
            end
        end
    end
    LS.softGlow(f)
    LS.mockFill(f)
end

-- 0.2.7.27: mockup fill, dark navy #141C26 at about 94 percent, on the Lodestar only.
LS.FILL_NAVY = LS.MEDIA .. "fill-navy"
LS.FILL_RGB = { 20 / 255, 28 / 255, 38 / 255 }
LS.FILL_A = 0.94
LS.HEADER_A = 0.92

-- 9-slice navy fill, corners LS.FILL_CORNER px, art corners 10 px of 64.
LS.FILL_CORNER = 10

function LS.navyFill(f, neo)
    if not neo.fillParts then
        local parts = {}
        for i = 1, 9 do
            local tx = f:CreateTexture(nil, "BACKGROUND", nil, 0)
            tx:SetTexture(LS.FILL_NAVY)
            parts[i] = tx
        end
        neo.fillParts = parts
    end
    local c = LS.FILL_CORNER
    local u = { 0, 10 / 64, 54 / 64, 1 }
    local n = 0
    for row = 1, 3 do
        for col = 1, 3 do
            n = n + 1
            local tx = neo.fillParts[n]
            pcall(tx.SetTexCoord, tx, u[col], u[col + 1], u[row], u[row + 1])
            tx:ClearAllPoints()
            local xs, ys
            if col == 1 then xs = { "TOPLEFT", 0, "TOPLEFT", c }
            elseif col == 2 then xs = { "TOPLEFT", c, "TOPRIGHT", -c }
            else xs = { "TOPRIGHT", -c, "TOPRIGHT", 0 } end
            if row == 1 then ys = { 0, -c }
            elseif row == 2 then ys = { -c, c }
            else ys = { c, 0 } end
            local topAnchor = (row == 3) and "BOTTOM" or "TOP"
            local botAnchor = (row == 1) and "TOP" or "BOTTOM"
            local function side(pt)
                return pt:gsub("TOP", ""):gsub("BOTTOM", "")
            end
            tx:SetPoint("TOPLEFT", f, topAnchor .. side(xs[1]), xs[2], ys[1])
            tx:SetPoint("BOTTOMRIGHT", f, botAnchor .. side(xs[3]), xs[4], ys[2])
            pcall(tx.SetVertexColor, tx, 1, 1, 1, LS.FILL_A)
            tx:Show()
        end
    end
end

function LS.mockFill(f)
    local neo = QM.NeonInfo and QM.NeonInfo(f)
    if not neo then
        return
    end
    local r, g, b = LS.FILL_RGB[1], LS.FILL_RGB[2], LS.FILL_RGB[3]
    -- Body fill: the shared fill texture stretched over the panel turns its rounded
    -- corners into large arcs and leaves the corners clear, so the Lodestar draws its
    -- own 9-slice fill from media/fill-navy.tga (64x64, 10 px rounded corners) with
    -- fixed-size corners. The shared body fill and header band are hidden.
    if neo.fill then
        pcall(neo.fill.SetVertexColor, neo.fill, 1, 1, 1, 0)
    end
    for _, key in ipairs({ "headerFill", "headerFade", "headerFadeA", "headerFadeB" }) do
        if neo[key] then
            pcall(neo[key].Hide, neo[key])
        end
    end
    LS.navyFill(f, neo)
    neo.lodestarFillAlpha = LS.FILL_A
end

function LS.softGlow(f)
    local neo = QM.NeonInfo and QM.NeonInfo(f)
    if neo and type(neo.glow) == "table" then
        for _, tx in ipairs(neo.glow) do
            pcall(tx.SetVertexColor, tx, 0.53, 0.80, 1.00, LS.GLOW_A)
        end
        LS.placeGlow(neo, f)
    end
    -- 0.2.7.27: mockup rim core is pale cyan-white; the art core (215,243,255) tinted
    -- with #E8F6FF lands near #C4EAFF. The glow stays #87CCFF.
    if neo and type(neo.rim) == "table" then
        for _, tx in ipairs(neo.rim) do
            pcall(tx.SetVertexColor, tx, LS.RIM_PALE[1], LS.RIM_PALE[2], LS.RIM_PALE[3], 1)
        end
    end
end

LS.GLOW_A = 0.55
LS.GLOW_OUT = 18      -- mockup glow is soft and a little wider than 12; shared chrome uses 24
LS.RIM_PALE = { 232 / 255, 246 / 255, 255 / 255 }

-- Same 9-slice placement as the shared chrome, with the Lodestar glow outset.
function LS.placeGlow(neo, f)
    local o = LS.GLOW_OUT
    local xe = { { "LEFT", -o }, { "LEFT", 32 - o }, { "RIGHT", o - 32 }, { "RIGHT", o } }
    local ye = { { "TOP", o }, { "TOP", o - 32 }, { "BOTTOM", 32 - o }, { "BOTTOM", -o } }
    local cells = { { 1, 1 }, { 1, 2 }, { 1, 3 }, { 2, 1 }, { 2, 3 }, { 3, 1 }, { 3, 2 }, { 3, 3 } }
    for n, rc in ipairs(cells) do
        local tx = neo.glow[n]
        if tx then
            local x0, x1, y0, y1 = xe[rc[2]], xe[rc[2] + 1], ye[rc[1]], ye[rc[1] + 1]
            tx:ClearAllPoints()
            tx:SetPoint("TOPLEFT", f, y0[1] .. x0[1], x0[2], y0[2])
            tx:SetPoint("BOTTOMRIGHT", f, y1[1] .. x1[1], x1[2], y1[2])
        end
    end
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
    LS.lastRebuild = GetTime and GetTime() or LS.lastRebuild
end

-- 0.2.7.15: quests that left the log (turned in, abandoned) are dropped from
-- a kept list, so a failed rebuild can never leave a stale row on screen.
function LS.dropGone(entries)
    local live = {}
    if QM.readLiveQuestLog then
        local ok, rows = pcall(QM.readLiveQuestLog)
        if ok and type(rows) == "table" then
            for _, row in ipairs(rows) do
                local q = asNumber(row.questID)
                if q then live[q] = true end
            end
        else
            return entries
        end
    end
    local out = {}
    for _, e in ipairs(entries or {}) do
        if e.lane == "pick" or live[e.qid] then out[#out + 1] = e end
    end
    return out
end

-- Rebuild under pcall. The first failure of the session is printed once to
-- chat; later ones are only counted.
function LS.safeRebuild(keepList)
    local ok, err = pcall(LS.rebuild, keepList)
    if ok then return true end
    LS.rebuildFailures = (LS.rebuildFailures or 0) + 1
    LS.lastRebuildError = tostring(err)
    if not LS.rebuildErrorShown then
        LS.rebuildErrorShown = true
        print("|cff88ccffQuestmeister|r Lodestar could not refresh: " .. tostring(err))
    end
    if LS.frame and LS.entries and LS.paint then
        pcall(LS.paint, LS.dropGone(LS.entries))
    end
    return false
end

-- Quest events: the log can lag the event, so a second rebuild follows.
LS.QUEST_EVENTS = { QUEST_ACCEPTED = true, QUEST_TURNED_IN = true, QUEST_REMOVED = true }
LS.LATE_REBUILD = 0.6

function LS.queueRebuild(ev)
    if not (C_Timer and C_Timer.After) then
        LS.safeRebuild()
        return
    end
    if ev and LS.QUEST_EVENTS[ev] and not LS._latePending then
        LS._latePending = true
        C_Timer.After(LS.LATE_REBUILD, function()
            LS._latePending = false
            LS.safeRebuild()
        end)
    end
    if LS._pending then
        return
    end
    LS._pending = true
    C_Timer.After(0.05, function()
        LS._pending = false
        LS.safeRebuild()
    end)
end

function LS.sync()
    if settingOn("lodestar") then
        LS.safeRebuild()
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
    if f and QM.ApplyNeonHeaderBand then
        QM.ApplyNeonHeaderBand(f, LS.heroH or LS.TOP_H)
    end
end

-- 22 px neon "Q" button just left of the wrap. Does not change row layout.
function LS.ensureToggle(f)
    f = f or LS.frame
    if not f then
        return nil
    end
    if f.toggle then
        LS.syncToggle()
        return f.toggle
    end
    local tog = CreateFrame("Button", "QuestmeisterListToggle", f)
    tog:SetSize(LS.TOGGLE_W, LS.TOGGLE_W)
    tog:SetPoint("TOPRIGHT", f, "TOPLEFT", -LS.TOGGLE_GAP, 0)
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
    tog.t = tog:CreateFontString(nil, "OVERLAY")
    -- Set the button font before any text so a missing font never errors.
    if tog.t.SetFont then
        pcall(tog.t.SetFont, tog.t, LS.FRIZ, 11, "")
    end
    if not (tog.t.GetFont and tog.t:GetFont()) and tog.t.SetFontObject then
        pcall(tog.t.SetFontObject, tog.t, rawget(_G, "GameFontHighlightSmall"))
    end
    tog.t:SetPoint("CENTER", tog, "CENTER", 0, 0)
    tog.t:SetText("Q")
    tog.t:SetTextColor(0.84, 0.90, 0.96)
    tog:SetScript("OnClick", function()
        -- Same function as the Questmeister key-assignment entry.
        if Questmeister and Questmeister.ToggleMain then
            Questmeister.ToggleMain()
        elseif NAV.TL and NAV.TL.toggle then
            NAV.TL.toggle()
            LS.syncToggle()
        end
    end)
    tog:SetScript("OnEnter", function(self)
        if GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            local open = NAV.TL and NAV.TL.shown and NAV.TL.shown()
            GameTooltip:SetText(open and "Hide the quest list" or "Show the quest list", 1, 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    tog:SetScript("OnLeave", function()
        if GameTooltip and GameTooltip.Hide then
            GameTooltip:Hide()
        end
    end)
    f.toggle = tog
    LS.toggle = tog
    LS.syncToggle()
    return tog
end

function LS.syncToggle()
    local tog = LS.toggle or (LS.frame and LS.frame.toggle)
    if not (tog and tog.t) then
        return
    end
    local open = NAV.TL and NAV.TL.shown and NAV.TL.shown()
    local a = open and 1 or 0.7
    if tog.edge and tog.edge.SetVertexColor then
        tog.edge:SetVertexColor(0.529, 0.800, 1.0, a)
    end
    if tog.t.SetTextColor then
        tog.t:SetTextColor(open and 1 or 0.84, open and 1 or 0.90, open and 1 or 0.96)
    end
end

function LS.wrapHasChrome()
    local neo = QM.NeonInfo and QM.NeonInfo(LS.frame)
    return neo and neo.glow and neo.rim and true or false
end

function LS.rowHasChrome(r)
    return r and r._neon and true or false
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
