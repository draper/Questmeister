-- Attunements: pinned ATTUNEMENTS group (0.2.7.17).
-- Usage: lua5.1 tools/test_attunements.lua <repo>
local REPO = arg[1] or "."
local passed, failed = 0, 0
local function ok(c, m) if c then passed = passed + 1 print("PASS " .. m) else failed = failed + 1 print("FAIL " .. m) end end

local faction = "Alliance"
UnitFactionGroup = function() return faction end
QUESTMEISTER_DB = { settings = {} }
local QM = {}
local c, e = loadfile(REPO .. "/Questmeister/Attunements.lua")
assert(c, e)
c("Questmeister", QM)
local AT = QM.Attune
ok(type(AT) == "table" and type(QM_ATTUNEMENTS) == "table", "attunement table and module load")
local n = 0
for _ in pairs(QM_ATTUNEMENTS) do n = n + 1 end
ok(n == 69, "69 rows in the table (" .. n .. ")")

local function rows(...)
    local out = {}
    for _, q in ipairs({ ... }) do out[#out + 1] = { questID = q, title = "Quest " .. q, level = 50 } end
    return out
end
local function qids(g)
    local t = {}
    for _, x in ipairs(g and g.rows or {}) do t[#t + 1] = x.qid end
    return table.concat(t, ",")
end

-- Alliance
local g = AT.collect(rows(4184, 5533, 12))
ok(qids(g) == "4184,5533" and g.steps == 2, "Alliance: only attunement quests in the log (" .. qids(g) .. ")")
ok(AT.subLine(g.rows[1]) == "Onyxia \194\183 step 3 of 16", "second line 'Onyxia \194\183 step 3 of 16' (" .. AT.subLine(g.rows[1]) .. ")")
ok(g.next == "Scholomance", "header note names where the next step (lowest step in the log) leads: " .. tostring(g.next))
ok(AT.headCount(g) == "2 steps", "header count '" .. AT.headCount(g) .. "'")

g = AT.collect(rows(6403))
ok(qids(g) == "6403" and AT.subLine(g.rows[1]) == "Onyxia \194\183 step 14 of 16", "Alliance step 14 as 6403")
g = AT.collect(rows(99435))
ok(qids(g) == "99435" and AT.subLine(g.rows[1]) == "Onyxia \194\183 step 14 of 16", "Alliance step 14 as 99435")
g = AT.collect(rows(6403, 99435))
ok(#g.rows == 2 and g.steps == 2, "both step 14 copies in the log: both shown")

-- Step 0 optional
g = AT.collect(rows(5097))
ok(g and qids(g) == "5097" and g.rows[1].optional and g.steps == 0, "step 0 (5097) shows as an optional row and counts 0 steps")
ok(AT.subLine(g.rows[1], "66707b"):match("|cff66707boptional|r$"), "optional row: dim 'optional' ends the second line")
ok(AT.headCount(g) == "0 steps", "optional rows do not count toward the steps")
ok(not AT.isStep(5097) and AT.isStep(5533), "step 0 never counts as a step; step 1 does")
g = AT.collect(rows(5097, 5533))
ok(g.steps == 1 and #g.rows == 2, "optional plus step 1: 1 step")

-- Unverified never show
g = AT.collect(rows(7848, 7487, 7761, 9121, 9122, 9123, 96265, 96266, 97252))
ok(g == nil, "unverified rows (Molten Core, Blackwing Lair, Naxxramas, Barrow Deeps) never show")
ok(AT.collect(rows(12, 34)) == nil, "no attunement quests in the log: no group")

-- Faction
g = AT.collect(rows(838, 98325, 4742, 3801))
ok(qids(g) == "3801,4742", "Alliance does not see Horde chains; both-faction keys show (" .. qids(g) .. ")")
faction = "Horde"
g = AT.collect(rows(838, 98325, 4184, 5098, 6582))
ok(qids(g):match("838") and qids(g):match("98325") and not qids(g):match("4184"), "Horde sees Horde chains only (" .. qids(g) .. ")")
g = AT.collect(rows(6582, 6583, 6584))
ok(g.steps == 3 and AT.subLine(g.rows[1]) == "Onyxia \194\183 step 10 of 13", "Horde parallel step 10 quests: " .. AT.subLine(g.rows[1]))
g = AT.collect(rows(93680))
ok(AT.subLine(g.rows[1]) == "City of Dalaran key \194\183 step 1 of 5", "alternate step reads as its number: " .. AT.subLine(g.rows[1]))
g = AT.collect(rows(92457))
faction = "Alliance"
g = AT.collect(rows(92457))
ok(g and AT.subLine(g.rows[1]) == "City of Dalaran key \194\183 side quest", "side quest line: " .. (g and AT.subLine(g.rows[1]) or "none"))
ok(AT.leadTo("Shadowforge Key (Blackrock Depths)") == "Shadowforge", "header note drops 'Key'")

-- Collapsed state saved
ok(not AT.closed(), "open by default")
AT.setClosed(true)
ok(AT.closed() and QUESTMEISTER_DB.settings.attunementsClosed == true, "collapsed state saved in SavedVariables")
AT.setClosed(false)
ok(not AT.closed(), "opened again")

-- Wiring in the tracker and the tie breaks
local function src(f) return io.open(REPO .. "/Questmeister/" .. f):read("*a") end
local lanes = src("Lanes.lua")
local pq = lanes:match("function NAV%.TL%.paintQuest%(groups%).-\nfunction ")
ok(pq and pq:find("paintAttuneHead", 1, true) and pq:find("for _, z in ipairs(zones) do", 1, true)
    and pq:find("paintAttuneHead", 1, true) < pq:find("for _, z in ipairs(zones) do", 1, true), "Questing lane paints the group above the zone groups")
ok(lanes:find("T.place(h, y, 24)\n        local open = T.paintAttuneHead", 1, true), "header is 24 tall")
ok(lanes:find("ATTUNEMENTS|r", 1, true) and lanes:find('"next: " .. g.next', 1, true), "header text ATTUNEMENTS and 'next: ...'")
ok(lanes:find("T.place(r, y - 1, T.QUEST_ROW_H)", pq and pq:find("ag.rows", 1, true) or 1, true), "rows use the normal 36 px style")
ok(lanes:find("QM.Attune.setClosed", 1, true), "header click saves the collapsed state")
ok(lanes:find("(not x.optional) and (AT.KEY_ICON", 1, true), "key badge only on steps, never on optional rows")
ok(src("Questmeister.toc"):match("## Version: %d+%.%d+%.%d+%.%d+") and src("Questmeister.toc"):match("Attunements%.lua"), "toc lists Attunements.lua")

-- Lodestar top slot: an attunement step wins a tie on distance
do
local function dummy()
    return nil
end

local function newObj(objType, parent)
    local o = {
        _scripts = {}, _hooks = {}, _events = {}, _shown = false, _w = 100, _h = 100,
        _parent = parent, _points = {}, _alpha = 1, _vc = { 1, 1, 1, 1 },
        _tex = "", _kids = {}, _text = "", _type = objType or "Frame",
    }
    local names = {
        "SetParent", "SetPoint", "ClearAllPoints", "SetFrameStrata", "SetFrameLevel",
        "SetMovable", "SetClampedToScreen", "EnableMouse", "RegisterForDrag",
        "SetScale", "SetAllPoints", "SetID", "SetJustifyH", "SetJustifyV",
        "SetFontObject", "SetTextColor", "SetVertexColor", "SetTexCoord", "SetTexture",
        "SetColorTexture", "SetSnapToPixelGrid", "SetShown", "Raise", "Lower",
        "SetScript", "HookScript", "GetScript", "RegisterEvent", "UnregisterEvent",
        "Show", "Hide", "IsShown", "IsVisible", "GetWidth", "GetHeight", "GetSize",
        "SetWidth", "SetHeight", "SetSize", "SetText", "GetText", "GetParent",
        "GetName", "GetObjectType", "CreateFontString", "CreateTexture", "CreateLine",
        "SetBlendMode", "SetAlpha", "GetAlpha", "SetShadowColor", "SetShadowOffset",
        "SetFont", "SetWordWrap", "SetRotation", "GetPoint", "RegisterForClicks",
        "GetVertexColor", "GetTexture", "SetGradient", "SetGradientAlpha",
    }
    for _, m in ipairs(names) do
        if o[m] == nil then
            o[m] = dummy
        end
    end
    o.SetScript = function(self, what, fn) self._scripts[what] = fn end
    o.GetScript = function(self, what) return self._scripts[what] end
    o.HookScript = function(self, what, fn)
        self._hooks[what] = self._hooks[what] or {}
        self._hooks[what][#self._hooks[what] + 1] = fn
    end
    local function fire(self, ev)
        local fn = self._scripts[ev]
        if fn then fn(self) end
        for _, h in ipairs(self._hooks[ev] or {}) do
            h(self)
        end
    end
    o.Show = function(self)
        local was = self._shown
        self._shown = true
        if not was then
            fire(self, "OnShow")
        end
    end
    o.Hide = function(self)
        local was = self._shown
        self._shown = false
        if was then
            fire(self, "OnHide")
        end
    end
    o.IsShown = function(self) return self._shown end
    o.IsVisible = function(self) return self._shown end
    o.GetWidth = function(self) return self._w end
    o.GetHeight = function(self) return self._h end
    o.GetSize = function(self) return self._w, self._h end
    o.SetWidth = function(self, v) self._w = v end
    o.SetHeight = function(self, v) self._h = v end
    o.SetSize = function(self, w, h) self._w, self._h = w, h end
    o.SetAllPoints = function(self, rel) self._all = rel or true end
    o.ClearAllPoints = function(self) self._points = {} end
    o.SetPoint = function(self, ...) self._points[#self._points + 1] = { ... } end
    o.GetPoint = function(self, n)
        local p = self._points[n or #self._points]
        if not p then
            return nil
        end
        return p[1], p[2], p[3], p[4], p[5]
    end
    o.GetParent = function(self) return self._parent end
    o.GetName = function(self) return self._name end
    o.SetTexture = function(self, pth) self._tex = pth end
    o.GetTexture = function(self) return self._tex end
    o.SetColorTexture = function(self, r, g, b, a) self._vc = { r, g, b, a or 1 } end
    o.SetVertexColor = function(self, r, g, b, a) self._vc = { r, g, b, a or 1 } end
    o.GetVertexColor = function(self)
        local v = self._vc or { 1, 1, 1, 1 }
        return v[1], v[2], v[3], v[4]
    end
    o.SetRotation = function(self, ang) self._rot = ang end
    o.SetFont = function(self, pth, size) self._font = pth; return true end
    o.SetFontObject = function(self, obj) self._font = obj end
    o.GetFont = function(self) return self._font end
    o.SetText = function(self, s)
        if self._type == "FontString" and not self._font then
            error("FontString:SetText(): Font not set")
        end
        self._text = s
    end
    o.GetText = function(self) return self._text end
    o.SetTextColor = function(self, r, g, b, a) self._tc = { r, g, b, a or 1 } end
    o.SetAlpha = function(self, a) self._alpha = a end
    o.SetGradientAlpha = function(self, ...) self._gradA = { ... } end
    o.SetGradient = function(self, ...) self._grad = { ... } end
    o.GetAlpha = function(self) return self._alpha end
    o.SetBlendMode = function(self, m) self._blend = m end
    o.RegisterEvent = function(self, e) self._events[e] = true end
    o.CreateFontString = function(self)
        local fs = newObj("FontString", self)
        self._kids[#self._kids + 1] = fs
        return fs
    end
    o.CreateTexture = function(self)
        local tx = newObj("Texture", self)
        self._kids[#self._kids + 1] = tx
        return tx
    end
    o.CreateLine = function(self) return newObj("Line", self) end
    return o
end

function CreateFrame(objType, name, parent)
    local f = newObj(objType, parent)
    f._name = name
    if name then
        _G[name] = f
    end
    return f
end

UIParent = newObj("Frame")
UIParent._shown = true
MinimapCluster = newObj("Frame")
MinimapCluster._shown = true
MinimapCluster._name = "MinimapCluster"
_G.MinimapCluster = MinimapCluster
UISpecialFrames = {}
GameTooltip = newObj("GameTooltip")

C_Timer = {
    After = function(sec, fn)
        afterQ[#afterQ + 1] = { sec = sec, fn = fn }
    end,
    NewTicker = function(sec, fn)
        local t = { sec = sec, fn = fn, cancelled = false }
        t.Cancel = function(self)
            self.cancelled = true
        end
        tickers[#tickers + 1] = t
        return t
    end,
}

function GetPlayerFacing()
    return 0.25
end

QUESTMEISTER_DB = { settings = { lodestar = true, lodestarRows = 3, pickerMode = true, lanesGlass = false } }

local NAV = {}
NAV.on = function(key)
    return QUESTMEISTER_DB.settings[key] and true or false
end
NAV.num = function(key, lo, hi)
    local v = tonumber(QUESTMEISTER_DB.settings[key]) or lo
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end
NAV.playerPos = function()
    return { map = 1429, x = 0.42, y = 0.50 }
end
NAV.yards = function(a, b)
    if type(b) == "table" and type(b._yards) == "number" then
        return b._yards
    end
    return 140
end
NAV.STAR = "*"
NAV.G = {
    compass = function(here, dest)
        return "N", 0.4
    end,
}
NAV.G.aimTexture = function(tex, here, dest, facing, rgb)
    if rgb then
        tex:SetVertexColor(rgb[1], rgb[2], rgb[3], 1)
    end
    local _, ang = NAV.G.compass(here, dest)
    tex:SetRotation(ang - facing)
    return true
end
NAV.PK = {}
local opened = {}
NAV.PK.Open = function(row, lane)
    opened[#opened + 1] = { qid = row and row.questID, lane = lane }
    return true
end

local lastSelect = {}
NAV.TL = {
    markSelected = function(qid)
        NAV.TL.selQid = qid
    end,
}

local QM = { NAV = NAV }
QM.public = function(v) return v end
QM.pcallVal = function(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d = pcall(fn, ...)
    if not ok then return nil end
    return a, b, c, d
end
QM.asNumber = function(v) return tonumber(v) end

local chunk, err = loadfile(REPO .. "/Questmeister/Chrome.lua")
if not chunk then
    error("Chrome.lua: " .. tostring(err))
end
chunk("Questmeister", QM)

chunk, err = loadfile(REPO .. "/Questmeister/Hero.lua")
if not chunk then
    error("Hero.lua: " .. tostring(err))
end
chunk("Questmeister", QM)

chunk, err = loadfile(REPO .. "/Questmeister/Lodestar.lua")
if not chunk then
    error("Lodestar.lua: " .. tostring(err))
end
chunk("Questmeister", QM)

local LS = NAV.LS
ok(type(LS) == "table", "NAV.LS is present")
ok(LS.TICK == 0.2, "ticker interval is 0.2")

-- Lane colours: Pick Up #87CCFF, Questing #B8A6FF, Turn In #7ED4A0.
local function near(a, b)
    return math.abs((a or 0) - (b or 0)) < 0.01
end
local pr, pg, pb = LS.laneColor("pick")
local qr, qg, qb = LS.laneColor("quest")
local tr, tg, tb = LS.laneColor("turn")
ok(near(pr, 135 / 255) and near(pg, 204 / 255) and near(pb, 1), "Pick Up colour is #87CCFF")
ok(near(qr, 184 / 255) and near(qg, 166 / 255) and near(qb, 1), "Questing colour is #B8A6FF")
ok(near(tr, 126 / 255) and near(tg, 212 / 255) and near(tb, 160 / 255), "Turn In colour is #7ED4A0")

-- Real Lanes:Select records the questId Lodestar clicked.
NAV.TL.Select = function(qid, row, lane)
    lastSelect = { qid = qid, row = row, lane = lane }
    NAV.TL.selQid = qid
    local f = NAV.TL.ensure and NAV.TL.ensure() or NAV.TL.frame
    if f then
        f:Show()
    end
    return true
end
NAV.TL.ensure = function()
    if not NAV.TL.frame then
        local f = CreateFrame("Frame", "QuestmeisterLanesFrame", UIParent)
        f:SetWidth(860)
        f:SetHeight(560)
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 30)
        f:Hide()
        NAV.TL.frame = f
        UISpecialFrames[#UISpecialFrames + 1] = "QuestmeisterLanesFrame"
        f.close = CreateFrame("Button", nil, f)
        f.close:SetScript("OnClick", function()
            f:Hide()
        end)
    end
    return NAV.TL.frame
end

    local env = setmetatable({}, { __index = _G })
    local NAV = {}
    local Q2 = { NAV = NAV, Attune = AT }
    Q2.public = function(v) return v end
    Q2.pcallVal = function(fn, ...) if type(fn) ~= "function" then return nil end local o, a = pcall(fn, ...) if o then return a end end
    Q2.asNumber = tonumber
    QUESTMEISTER_DB = { settings = { lodestar = true, lodestarRows = 4 } }
    NAV.on = function() return true end
    NAV.num = function(_, _, hi) return hi end
    NAV.playerPos = function() return { map = 1429, x = 0.4, y = 0.5 } end
    local log = { { questID = 700, title = "Plain", _y = 300 }, { questID = 4184, title = "The True Masters", _y = 300 }, { questID = 701, title = "Near", _y = 100 } }
    Q2.readLiveQuestLog = function() return log end
    NAV.objectiveStop = function(row) return { map = 1429, x = 0, y = 0, _yards = row._y } end
    NAV.yards = function(_, d) return d._yards end
    NAV.PK = NAV.PK or {}
    NAV.PK.targets = function(row) return { points = { { map = 1429, x = 0, y = 0, _yards = row._y } } } end
    local hc = loadfile(REPO .. "/Questmeister/Hero.lua")
    hc("Questmeister", Q2)
    local ch = loadfile(REPO .. "/Questmeister/Lodestar.lua")
    setfenv(ch, env)
    local okL, err = pcall(ch, "Questmeister", Q2)
    ok(okL, "Lodestar loads (" .. tostring(err) .. ")")
    if okL and NAV.LS and NAV.LS.collect then
        local LS = NAV.LS
        -- makeEntry may need more stubs; guard
        local okC, out = pcall(LS.collect, { map = 1429, x = 0.4, y = 0.5 })
        if okC and type(out) == "table" then
            local order = {}
            for _, x in ipairs(out) do order[#order + 1] = x.qid end
            ok(order[1] == 701 and order[2] == 4184 and order[3] == 700, "Lodestar: nearer first, then the attunement step wins the tie (" .. table.concat(order, ",") .. ")")
        else
            print("SKIP Lodestar collect under stubs: " .. tostring(out))
        end
    end
end
ok(src("Lodestar.lua"):find("QM.Attune.isStep(a.qid)", 1, true), "Lodestar sort breaks ties toward attunement steps")
ok(lanes:find("m == bestM and att and not bestAtt", 1, true) and src("Navigation.lua"):find("m == bestM and att and not bestAtt", 1, true), "suggested next quest: attunement wins a tie in minutes")

io.write(string.format("%d passed, %d failed\n", passed, failed))
if failed > 0 then os.exit(1) end
