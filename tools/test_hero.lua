-- Hero (0.2.7.18): the next-step hero at the top of the Lodestar tracker.
-- Usage: lua5.1 tools/test_lodestar.lua <repo>

local REPO = arg[1] or "."
local failed, passed = 0, 0

local function ok(cond, name)
    if cond then
        passed = passed + 1
        io.write("PASS ", name, "\n")
    else
        failed = failed + 1
        io.write("FAIL ", name, "\n")
    end
end

local tickers = {}
local afterQ = {}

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
local function near(a, b) return math.abs((a or 0) - (b or 0)) < 0.01 end

-- Record font sizes and wrap on every font string made from here on.
do
    local cf = CreateFrame
    CreateFrame = function(...)
        local fr = cf(...)
        local mk = fr.CreateFontString
        fr.CreateFontString = function(self, ...)
            local fs = mk(self, ...)
            local sf = fs.SetFont
            fs.SetFont = function(x, pth, size, fl) x._size = size return sf(x, pth, size, fl) end
            fs.SetWordWrap = function(x, v) x._wrap = v end
            return fs
        end
        return fr
    end
end

-- ===================================================================== hero tests (0.2.7.18)
local H = QM.Hero
-- 0.2.7.27: line 2 colours the place grey and the distance white; compare the plain words.
local function plain(t)
    return (tostring(t or ""):gsub("|cff9aa4af(.-)|r", "%1"):gsub("|cffe8edf2(.-)|r", "%1"))
end
do
    local l2 = H.line2
    H.line2 = function(...) return plain(l2(...)) end
end
ok(type(H) == "table" and type(H.build) == "function", "Hero module loaded")

-- Real map maths for the stub: 1 map unit = 2000 yards; compass as in Guide.lua.
local here = { map = 1429, x = 0.50, y = 0.50 }
local crossing = "ok"
NAV.playerPos = function() return here end
NAV.yards = function(a, b)
    if not (a and b) or a.map ~= b.map then return nil end
    return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) * 2000
end
NAV.minutes = function(a, b)
    local yd = NAV.yards(a, b)
    return yd and yd / 450 or nil
end
NAV.G.compass = function(h, p)
    local dx, dy = p.x - h.x, h.y - p.y
    if math.abs(dx) < 0.0005 and math.abs(dy) < 0.0005 then return "here" end
    local deg = math.deg(math.atan2(dx, dy)) % 360
    local names = { "N", "NE", "E", "SE", "S", "SW", "W", "NW" }
    return names[(math.floor((deg + 22.5) / 45) % 8) + 1], math.atan2(-dx, dy)
end
NAV.G.crossing = function() return crossing end
NAV.G.where = function(dest) return "Dun Morogh", dest and dest.sub, nil end
QM.TurnGroups = {
    place = function(row) return { who = row._who, town = row._town, zone = row._zone } end,
    townAt = function() return nil end,
}
local attune = loadfile(REPO .. "/Questmeister/Attunements.lua")
attune("Questmeister", QM)

local function obj(text, typ, have, need, finished)
    return { text = text, type = typ, have = have, need = need, finished = finished or false }
end
local function qrow(qid, title, objs, extra)
    local r = { questID = qid, title = title, objectives = objs }
    for k, v in pairs(extra or {}) do r[k] = v end
    return r
end
local function qentry(qid, title, objs, dest, extra)
    local e = { qid = qid, title = title, lane = "quest", row = qrow(qid, title, objs), dest = dest,
        place = "Kharanos", elite = false, starred = false }
    e.yards = dest and NAV.yards(here, dest) or nil
    for k, v in pairs(extra or {}) do e[k] = v end
    return e
end
local north = { map = 1429, x = 0.50, y = 0.40, sub = "Gnomeregan Approach" }

-- Every objective wording
local function act(o, title, place, extra)
    local e = qentry(900, title or "A Quest", { o }, north, extra)
    return (H.action(e, place or "Kharanos"))
end
ok(act(obj("Dark Iron Dwarf slain: 0/6", "monster", 0, 6)) == "Kill Dark Iron Dwarf 0/6", "Kill <name> 0/6, count after a space (mockup)")
ok(act(obj("Rough Quarry Chunk: 2/8", "item", 2, 8)) == "Collect Rough Quarry Chunk 2/8", "Collect <item> 2/8, count after a space (mockup)")
ok(act(obj("Crate of Foodstuffs: 0/3", "object", 0, 3)) == "Interact with Crate of Foodstuffs 0/3", "object objective reads Interact with <name> 0/3, count after a space (mockup)")
ok(act(obj("Rend Blackhand slain: 0/1", "monster", 0, 1)) == "Kill Rend Blackhand", "a single kill has no 0/1")
ok(act(obj("Gnoll Paw: 0/1", "item", 0, 1)) == "Collect Gnoll Paw", "a single item has no 0/1")
ok(act(obj("Use the Empty Jar", "event", nil, nil)) == "Use the Empty Jar at Kharanos", "Use <item> at <place>")
ok(act(obj("Use the Empty Jar at the well", "event", nil, nil)) == "Use the Empty Jar at the well", "Use <item> keeps its own place")
ok(act(obj("Explore Stonewrought Dam", "event", nil, nil)) == "Explore Stonewrought Dam", "Explore <place>")
ok(act(obj("Discover the Frostmane Hold", "event", nil, nil)) == "Explore the Frostmane Hold", "Discover reads Explore <place>")
ok(act(obj("Cleanse the shrine", "event", nil, nil)) == "Complete Cleanse the shrine", "unknown event starts with a verb")
ok(act(obj("Speak with Gilthares", "event", nil, nil)) == "Speak with Gilthares", "wording that starts with a verb is kept")
ok(act(obj("Earn Darnassus", "reputation", nil, nil)) == "Earn standing with Earn Darnassus", "reputation objective starts with a verb")
-- Escort: not started, then running
H.escort = {}
local esc = qentry(901, "Escort Mikhail", { obj("Escort Mikhail to safety", "event", nil, nil) }, north)
ok((H.action(esc, "Kharanos")) == "Talk to Mikhail to start the escort", "escort not started: Talk to <NPC> to start the escort")
H.noteEscort(901, 40)
ok((H.action(esc, "Kharanos")) == "Talk to Mikhail to start the escort", "an escort 40 yd away is not started")
H.noteEscort(901, 6)
ok((H.action(esc, "Kharanos")) == "Stay with Mikhail", "escort running: Stay with <NPC>")
H.forget({})
ok(not H.escortRunning(901), "escort state is forgotten when the quest leaves the log")
-- the first unfinished objective is the one shown
local two = qentry(902, "Two Parts", { obj("Bear Paw: 8/8", "item", 8, 8, true), obj("Mangled Bear slain: 1/4", "monster", 1, 4) }, north)
ok((H.action(two, "Kharanos")) == "Kill Mangled Bear 1/4", "finished objectives are skipped")
-- complete quest, pickup
local turnRow = qrow(903, "The Night Watch", {}, { _who = "Althea Ebonlocke", _town = "Darkshire", _zone = "Duskwood" })
local te = { qid = 903, title = "The Night Watch", lane = "turn", row = turnRow, dest = north, place = "Darkshire", yards = 800 }
ok((H.action(te)) == "Turn in The Night Watch", "complete quest: Turn in <quest name>, no dot (mockup)")
local pe = { qid = 904, title = "Gold Dust", lane = "pick", row = { questID = 904 }, dest = north, place = "Kharanos", who = "Grelin", yards = 50 }
ok((H.action(pe)) == "Pick up Gold Dust", "pickup: Pick up <quest name>, no dot (mockup)")

-- Line 2 and the compass
local D = " \194\183 "
local dim = "|cff66707b"
local info = H.build(qentry(905, "Bears", { obj("Mangled Bear slain: 0/4", "monster", 0, 4) }, north), nil, here, {})
ok(info.where == "Gnomeregan Approach", "where uses the subzone")
ok(H.line2(info, here) == "200 yd  Gnomeregan Approach", "line 2: <place> \194\183 N yd <compass> \194\183 ~N min \194\183 straight line (" .. H.line2(info, here) .. ")")
local dirs = { N = { 0, -0.1 }, NE = { 0.1, -0.1 }, E = { 0.1, 0 }, SE = { 0.1, 0.1 }, S = { 0, 0.1 }, SW = { -0.1, 0.1 }, W = { -0.1, 0 }, NW = { -0.1, -0.1 } }
local okAll = true
for name, d in pairs(dirs) do
    local dest = { map = 1429, x = 0.5 + d[1], y = 0.5 + d[2] }
    if H.compass(here, dest) ~= name then okAll = false print("  compass " .. name .. " gave " .. tostring(H.compass(here, dest))) end
end
ok(okAll, "eight compass points")
ok(H.line2({ role = "quest", where = "X", dest = { map = 1429, x = 0.6, y = 0.5 }, mode = "straight" }, here):match("^200 yd  X$"), "east, 200 yd, no compass (mockup)")
-- minutes
ok(H.minutesText(here, { map = 1429, x = 0.5, y = 0.95 }) == "~2 min", "~N min from the run speed (900 yd = 2 min)")
-- turn-in and pickup line 2
local tinfo = H.build(te, nil, here, {})
ok(tinfo.role == "turn" and H.line2(tinfo, here) == "200 yd  Althea Ebonlocke" .. D .. "Darkshire", "turn-in line 2 keeps the distance: <NPC> \194\183 <town> \194\183 N yd \194\183 straight line (" .. H.line2(tinfo, here) .. ")")
-- 0.2.7.19: turn-in and pick-up distance, comma grouped, tag last
local far = { map = 1429, x = 0.50, y = 0.50 - 2100 / 2000 }
local fte = { qid = 908, title = "The Night Watch", lane = "turn", row = turnRow, dest = far, place = "Darkshire" }
ok(H.line2(H.build(fte, nil, here, {}), here) == "2,100 yd  Althea Ebonlocke" .. D .. "Darkshire", "turn-in line 2: yards are comma grouped, tag last (" .. H.line2(H.build(fte, nil, here, {}), here) .. ")")
ok(H.groupYards(999) == "999" and H.groupYards(1234567) == "1,234,567", "comma grouping")
local pinfo = H.build(pe, nil, here, {})
ok(pinfo.role == "pick" and H.line2(pinfo, here):match("^200 yd  Grelin" .. D .. "Gnomeregan Approach$"), "pick-up line 2 keeps the distance (" .. H.line2(pinfo, here) .. ")")
local rfte = { qid = 909, title = "Road turn", lane = "turn", row = turnRow, dest = far, routeMode = "road" }
ok(H.line2(H.build(rfte, nil, here, {}), here):match("^2,100 yd  ") and not H.line2(H.build(rfte, nil, here, {}), here):match("via road"), "the route tag stays last on a road route")
ok(H.line2(H.build(fte, nil, here, {}), here, "Flight master 40 yd") == "Flight master 40 yd" .. D .. dim .. "via flight|r", "a flight leg still replaces a turn-in line 2")
local ute = { qid = 910, title = "Lost ender", lane = "turn", row = turnRow, dest = nil }
local uinfo = H.build(ute, nil, here, {})
ok(H.line2(uinfo, here) == "distance unknown  Althea Ebonlocke" .. D .. "Darkshire", "unknown NPC spot: distance unknown in place of the yards (" .. H.line2(uinfo, here) .. ")")
local other = { map = 1411, x = 0.5, y = 0.5 }
local ote = { qid = 911, title = "Other map", lane = "turn", row = turnRow, dest = other }
ok(H.line2(H.build(ote, nil, here, {}), here):match("^distance unknown"), "no yards across maps: distance unknown")
ok(H.whoUnknown(uinfo, here) and not H.whoUnknown(tinfo, here) and not H.whoUnknown(info, here), "whoUnknown: only a turn-in or pick-up without a distance")
local upe = { qid = 912, title = "Lost giver", lane = "pick", row = { questID = 912 }, dest = nil, who = "Grelin", place = "Kharanos" }
ok(H.line2(H.build(upe, nil, here, {}), here):match("^distance unknown"), "pick-up with unknown NPC spot: distance unknown")
-- the tag hook
local r1 = qentry(906, "Road", { obj("Mangled Bear slain: 0/4", "monster", 0, 4) }, north, { routeMode = "road" })
ok(not H.line2(H.build(r1, nil, here, {}), here):match("via road") and H.line2(H.build(r1, nil, here, {}), here):match("^[%d,]+ yd"), "route mode road ends line 2 with 'via road'")
NAV.routeMode = function(e) return "road" end
ok(H.routeMode(r1) == "road" and H.routeMode(esc) == "road", "NAV.routeMode drives the tag")
NAV.routeMode = nil
ok(H.routeMode(esc) == "straight", "default route mode is straight line")
ok(H.line2(H.build(qentry(907, "x", { obj("Cleanse the shrine", "event") }, nil), nil, here, {}), here):match("^distance unknown") and not H.line2(H.build(qentry(907, "x", { obj("Cleanse the shrine", "event") }, nil), nil, here, {}), here):match("straight line"), "the tag ends line 2 even with no target")
ok(H.line2(info, here, "Flight master 40 yd"):match("^Flight master 40 yd" .. D .. dim .. "via flight|r$"), "a flight leg replaces place and distance, tag via flight")

-- Why
local ctx = { nearest = 905, turnGroupSize = function() return 1 end }
ok(H.why(qentry(905, "Bears", { obj("a", "monster", 0, 2) }, north), ctx) == "closest", "why: closest")
ok(H.why(qentry(4184, "The True Masters", { obj("a", "monster", 0, 2) }, north), ctx) == "attunement step", "why: attunement step")
ok(H.why(te, { turnGroupSize = function() return 3 end }) == "finishes a turn-in group", "why: finishes a turn-in group")
ok(H.why(pe, ctx) == "best XP per minute", "why: best XP per minute (pick up)")
ok(H.why(qentry(910, "Far", { obj("a", "monster", 0, 2) }, north), { nearest = 1 }) == "next on your route", "why: fallback")

-- Hero frame and layout
local f = LS.ensure()
local h = LS.hero
ok(h and h._name == "QuestmeisterLodestarHero", "hero frame exists")
ok(h:GetWidth() == LS.W and LS.TOP_H == 56 and LS.HERO_DISC == 44, "0.2.7.27 mockup: hero is full width, 56 tall, 44 px disc")
ok(h.arrow._w == 25 and h.arrow._h == 25 and h.disc and h.pill, "0.2.7.27 mockup: 25 px arrow inside a dark disc with a thin ring")
local vr, vg, vb = h.arrow:GetVertexColor()
ok(near(vr, 0.784) and near(vg, 0.831) and near(vb, 1.0), "0.2.7.27 mockup: hero arrow is pale #C8D4FF")
ok(h.line1._size == 13 and h.line2._size == 12, "0.2.7.27 mockup: title 13 px, line 2 12 px")
ok(h.line1._wrap == false, "0.2.7.27 mockup: the title stays on one line")
ok(near(h.line1._tc[1], 0.949) and near(h.line1._tc[2], 0.929) and near(h.line1._tc[3], 0.886), "0.2.7.27 mockup: title is #F2EDE2")
ok(near(h.line3._tc[1], 0.561) and near(h.line3._tc[2], 0.663) and near(h.line3._tc[3], 0.761), "line 3 is #8FA9C2")
ok(h:GetScript("OnUpdate") == nil, "hero has no OnUpdate")

local function names(list) local t = {} for _, e in ipairs(list) do t[#t + 1] = e.qid end return table.concat(t, ",") end
local bears = qentry(10, "Beasts of the Dun", { obj("Dark Iron Dwarf slain: 0/6", "monster", 0, 6) }, north, { starred = true })
local jar = qentry(11, "Jar Wars", { obj("Use the Empty Jar", "event") }, { map = 1429, x = 0.6, y = 0.5, sub = "Stonewatch" })
local tin = { qid = 12, title = "The Night Watch", lane = "turn", row = qrow(12, "The Night Watch", {}, { _who = "Althea Ebonlocke", _town = "Darkshire" }), dest = { map = 1429, x = 0.5, y = 0.9 }, place = "Darkshire" }
tin.yards = NAV.yards(here, tin.dest)
local list = { bears, jar, tin }
LS.paint(list)
f:Show()
ok(LS.heroEntry == bears and h.entry == bears, "the hero is the top entry")
ok(h.line1._text == "Kill Dark Iron Dwarf 0/6", "hero line 1 text")
ok(not tostring(h.line1._text):match("0/1"), "no 0/1 headline")
ok(h.chip and not h.chip:IsShown() and h.chipGlyph and not h.chipGlyph:IsShown(), "0.2.7.30: the hero lane chip is not shown")
ok(not h.line3:IsShown(), "0.2.7.27 mockup: no why line under line 2")
ok(LS.heroDiv and LS.heroDiv:IsShown(), "0.2.7.27: faint divider under the hero")
ok(plain(h.line2._text):match("^200 yd  Gnomeregan Approach$"), "hero line 2 text: yards then place (" .. plain(h.line2._text) .. ")")
ok(h.line3._text == "closest", "hero line 3 text")
ok(not (LS.thenFs and LS.thenFs._shown), "mockup: no Then line under the hero")
ok(LS.heroH == 56, "hero is 56 tall")
ok(LS.rows[1].entry == jar and LS.rows[2].entry == tin, "mockup: no Then line, so the list starts at the second entry")
ok(LS.rows[1].entry ~= bears and LS.rows[2].entry ~= bears, "the hero step is not repeated as a list row")
ok(not LS.rows[1].num:IsShown() and LS.rows[1].arrow:IsShown() and LS.rows[1].ring:IsShown(), "0.2.7.27 mockup: list rows show a small ring and arrow, no number")
ok(LS.rows[1]:GetHeight() == 26, "0.2.7.27 mockup: list rows are 26 tall")
local seen = {}
for _, r in ipairs(LS.rows) do if r:IsShown() and r.entry then seen[#seen + 1] = r.entry.qid end end
local repeats = false
for _, q in ipairs(seen) do if q == bears.qid then repeats = true end end
ok(not repeats, "the hero quest does not repeat in the list")
ok(LS.rows[2].yards._text == "800 yd" and LS.rows[1].yards._text ~= nil, "each list row has its own distance (" .. tostring(LS.rows[1].yards._text) .. ", " .. tostring(LS.rows[2].yards._text) .. ")")
ok(LS.rows[1].chip._shown ~= true and LS.rows[2].chip._shown ~= true, "no lane tag on list rows")
ok(f:GetHeight() == 56 + 26 + 26 + LS.BOTTOM_PAD, "wrap height: hero, two list rows, pad")
local neo = QM.NeonInfo(f)
ok(neo and neo.headerH == 56, "the Lodestar rim and glow band covers the hero")

-- Pill: blue for a quest, green for a turn-in
local function near3(c, r, g, b) return near(c[1], r) and near(c[2], g) and near(c[3], b) end
local pr1, pg1, pb1 = h.laneRing:GetVertexColor()
local sr1 = h.pill:GetVertexColor()
ok(pr1 < 0.7 and pr1 > 0.5 and math.abs(pr1 - pb1) < 0.12 and not h.pillGreen, "0.2.7.27 mockup: thin inner ring is steel, not violet")
ok(sr1 < 0.6 and sr1 > 0.4, "mockup: the outer medallion ring is dimmer steel grey")
LS.paint({ tin, bears })
local pr2, pg2, pb2 = h.laneRing:GetVertexColor()
local sr2 = h.pill:GetVertexColor()
ok(h.pillGreen and pr2 < 0.7 and pr2 > 0.5 and math.abs(pr2 - pb2) < 0.12 and sr2 < 0.7, "turn-in hero keeps the steel rings (" .. tostring(pr2) .. ")")
ok(h.line1._text == "Turn in The Night Watch" and plain(h.line2._text):match("^[%d,]+ yd  Althea Ebonlocke"), "turn-in hero text (" .. tostring(h.line1._text) .. ", " .. plain(h.line2._text) .. ")")
LS.paint(list)

-- Dimmed arrow
local function alpha(t) return t._alpha end
crossing = "ok"
LS.aimAll()
ok(alpha(h.arrow) == 1 and h.dimmed == false, "arrow is full strength when the straight line is clear")
crossing = "cliff"
H.flagCache = {}
LS.aimAll()
ok(alpha(h.arrow) == 0.6 and h.dimmed == true, "arrow dims to 0.6 when the terrain gate flags the straight line")
ok(not plain(h.line2._text):match("straight line"), "mockup: no route tag on line 2 (" .. plain(h.line2._text) .. ")")
crossing = "unknown"
H.flagCache = {}
LS.aimAll()
ok(alpha(h.arrow) == 1, "unknown terrain never dims")
crossing = "cliff"
H.flagCache = {}
bears.routeMode = "road"
LS.paint(list)
ok(alpha(h.arrow) == 1, "a road route is not dimmed")
bears.routeMode = nil
crossing = "ok"
H.flagCache = {}
LS.paint(list)

-- Arrow follows the bearing; line 2 follows the player
local rot0 = h.arrow._rot
here = { map = 1429, x = 0.40, y = 0.50 }
LS.aimAll()
ok(h.arrow._rot ~= nil and h.arrow._rot ~= rot0, "the arrow turns when the player moves")
ok(plain(h.line2._text):match("^283 yd  "), "line 2 distance and compass follow the player (" .. plain(h.line2._text) .. ")")
here = { map = 1429, x = 0.50, y = 0.50 }
LS.aimAll()

-- Escort hero in place
LS.paint({ esc, bears })
ok(h.line1._text == "Talk to Mikhail to start the escort", "escort hero before it starts")
esc.dest = { map = 1429, x = 0.5, y = 0.502 }
LS.aimAll()
ok(h.line1._text == "Stay with Mikhail", "escort hero switches to Stay with <NPC> at the giver")
H.escort = {}
esc.dest = north
LS.paint(list)

-- Wrapping: a two-line headline grows the hero, text is never cut off
local oldGet = h.line1.GetStringHeight
h.line1.GetStringHeight = function() return 36 end
LS.paint(list)
ok(LS.heroH == 56, "0.2.7.27 mockup: the hero stays 56 tall, the title is one line (" .. tostring(LS.heroH) .. ")")
h.line1.GetStringHeight = oldGet
LS.paint(list)
ok(LS.heroH == 56, "hero is 56 tall when the headline fits")

-- Ticker: 0.2 s, only while shown and with a target
local function live()
    local n = 0
    for _, t in ipairs(tickers) do if not t.cancelled then n = n + 1 end end
    return n
end
LS.cancelTicker()
ok(live() == 0, "no ticker after cancel")
LS.startTicker()
ok(live() == 1, "ticker starts with a target")
local tk
for _, t in ipairs(tickers) do if not t.cancelled then tk = t end end
ok(tk.sec == 0.2, "ticker runs every 0.2 s")
LS.startTicker()
ok(live() == 1, "a second start does not add a ticker")
f:Hide()
ok(live() == 0, "hiding the tracker cancels the ticker")
f:Show()
ok(live() == 1, "showing the tracker starts it again")
local tfn
for _, t in ipairs(tickers) do if not t.cancelled then tfn = t.fn end end
f._shown = false
tfn()
ok(live() == 0, "a tick on a hidden tracker cancels the ticker")
f:Show()
ok(live() == 1, "shown again, ticking again")
local noDest = qentry(20, "Nowhere", { obj("Mangled Bear slain: 0/4", "monster", 0, 4) }, nil)
LS.paint({ noDest })
ok(live() == 0, "no target: the ticker is cancelled")
LS.startTicker()
ok(live() == 0, "no target: the ticker does not start")
LS.paint({})
ok(live() == 0 and not h:IsShown() and LS.rows[1].line1._text == "No nearby quests", "no entries: hero hidden, quiet line shown, no ticker")
LS.paint(list)
ok(h:IsShown() and live() == 1, "entries again: hero shown, ticker running")

-- 0.2.7.19: turn-in hero keeps the distance; unknown NPC spot dims the arrow
crossing = "ok"
H.flagCache = {}
LS.paint({ tin, bears })
ok(plain(h.line2._text) == "800 yd  Althea Ebonlocke" .. D .. "Darkshire", "turn-in hero line 2 keeps the distance (" .. tostring(plain(h.line2._text)) .. ")")
ok(alpha(h.arrow) == 1, "known NPC spot: arrow full strength")
local lost = { qid = 13, title = "Lost ender", lane = "turn", row = qrow(13, "Lost ender", {}, { _who = "Althea Ebonlocke", _town = "Darkshire" }), dest = nil, place = "Darkshire" }
LS.paint({ lost, bears })
ok(LS.heroEntry == lost and plain(h.line2._text) == "distance unknown  Althea Ebonlocke" .. D .. "Darkshire", "unknown NPC spot hero line 2 (" .. tostring(plain(h.line2._text)) .. ")")
ok(alpha(h.arrow) == 0.4 and h.dimmed == true and h.arrow:IsShown(), "0.2.7.31: unknown NPC spot (no target) shows the arrow dimmed to 0.4")
LS.paint({ tin, bears })
ok(alpha(h.arrow) == 1 and h.dimmed == false, "back to a known spot: arrow full strength again")
LS.paint(list)

-- 0.2.7.20: road routes in the hero
local rc = loadfile(REPO .. "/Questmeister/RoadGraphData.lua")
rc("Questmeister", QM)
rc = loadfile(REPO .. "/Questmeister/RoadRoute.lua")
rc("Questmeister", QM)
local RR = QM.RoadRoute
UnitFactionGroup = function() return "Alliance" end
local lastAim
local origAim = LS.aimTexture
LS.aimTexture = function(tex, a, p, ...) lastAim = p return origAim(tex, a, p, ...) end
local function rpt(id) local n = RR.graph.nodes[id] return { map = n.map, x = n.x, y = n.y } end
local function reset() H.flagCache = {} RR.invalidate() end

-- a flagged straight line takes the road; the node is unverified, so the tag says est.
here = { map = 1429, x = 0.42, y = 0.50 }
crossing = "cliff"
reset()
LS.paint(list)
ok(LS.heroEntry == bears, "road: the hero is still the top entry")
ok(plain(h.line2._text):match("^%d+ yd  ") and not plain(h.line2._text):match("via road"), "road: line 2 ends 'via road (est.)' when a node is unverified (" .. tostring(plain(h.line2._text)) .. ")")
    ok(plain(h.line2._text):match("^%d+ yd  Gnomeregan Approach$"), "road: yards then place, no compass, minutes or tag (" .. plain(h.line2._text) .. ")")
ok(alpha(h.arrow) == 1 and h.dimmed == false, "road: the arrow stays at full brightness on a road route")
local node = RR.aimPoint(bears, here)
ok(node and node ~= bears.dest and lastAim == node, "road: the arrow aims at the next node, not the target")
local sl = RR.get(bears).slot
here = { map = 1429, x = node.x + 0.005, y = node.y }
LS.aimAll()
ok(RR.get(bears).slot == sl + 1 and lastAim ~= node, "road: within 25 yd the arrow moves on to the following node")

-- every node verified: plain "via road"
here = rpt("WET_MENETHIL_FP")
local inn = qentry(30, "Innkeeper Helbrek", { obj("Talk to Helbrek", "event") }, { map = 1437, x = 0.107, y = 0.61, sub = "Menethil Harbor" })
reset()
LS.paint({ inn, bears })
    ok(plain(h.line2._text):match("^%d+ yd  ") and not plain(h.line2._text):match("via road"), "road: no tag when every node is verified (" .. tostring(plain(h.line2._text)) .. ")")
ok(alpha(h.arrow) == 1, "road: verified route, arrow bright")

-- a flight leg
local south = qentry(31, "Goldshire job", { obj("Talk to Gryan", "event") }, rpt("ELW_GOLDSHIRE"))
reset()
LS.paint({ south, bears })
ok(plain(h.line2._text):match("^Menethil Harbor flight master \194\183 right here \194\183 then fly to Stormw\105nd %(if known%) \194\183 ~%d+ min \194\183 |cff66707bvia flight|r$"), "road: a flight leg names the master, then the flight (" .. tostring(plain(h.line2._text)) .. ")")
ok(alpha(h.arrow) == 1 and lastAim.map == 1437, "road: the arrow points at the flight master")

-- turn-in on another map keeps a distance from the route
here = { map = 1429, x = 0.42, y = 0.50 }
local far = { qid = 32, title = "Far Turn", lane = "turn", row = qrow(32, "Far Turn", {}, { _who = "Sentinel Hill guard", _town = "Sentinel Hill" }), dest = rpt("WES_SENTINEL"), place = "Sentinel Hill" }
reset()
LS.paint({ far, bears })
    ok(plain(h.line2._text):match("^[%d,]+ yd  Sentinel Hill guard"), "road: a turn-in on another map shows the route yards (" .. tostring(plain(h.line2._text)) .. ")")
ok(alpha(h.arrow) == 1 and h.dimmed == false, "road: a known road to another map does not dim the arrow")

-- no road route: dim, straight line tag
local lost2 = qentry(33, "Far Away", { obj("Mangled Bear slain: 0/4", "monster", 0, 4) }, { map = 1600, x = 0.5, y = 0.5, sub = "Somewhere" })
reset()
LS.paint({ lost2, bears })
ok(not plain(h.line2._text):match("straight line") and not plain(h.line2._text):match("via road"), "no route: the tag stays 'straight line'")
ok(alpha(h.arrow) == 0.6 and h.dimmed == true, "no route: the arrow dims to 0.6")
-- the gate flags the line but no node is near: still dim
local noNode = qentry(34, "Far Bears", { obj("Mangled Bear slain: 0/4", "monster", 0, 4) }, { map = 1429, x = 0.99, y = 0.99, sub = "Edge" })
here = { map = 1429, x = 0.42, y = 0.50 }
RR.MAX_SNAP_YD = 100
reset()
LS.paint({ noNode, bears })
ok(alpha(h.arrow) == 0.6 and not plain(h.line2._text):match("straight line"), "no route: a flagged line with no node near the target dims the arrow")
RR.MAX_SNAP_YD = 1500
crossing = "ok"
reset()
LS.paint(list)
ok(not plain(h.line2._text):match("straight line") and alpha(h.arrow) == 1, "a clear gate on the same map keeps the arrow bright")

-- why line
local saved = RR.saferSecs
RR.saferSecs = function() return 40 end
ok(H.why(bears, {}) == "safer road, +40 sec", "why: 'safer road, +40 sec' when the danger cost changed the choice")
ok(H.why(bears, { chosen = bears.qid }) == "you picked it", "why: a picked quest keeps its reason")
RR.saferSecs = saved
ok(H.why(bears, {}) ~= "safer road, +40 sec", "why: back to the usual reasons")

-- the timer
f:Hide()
f:Show()
ok(RR.timer ~= nil and not RR.timer.cancelled, "the recompute timer runs while the tracker shows a target")
f:Hide()
ok(RR.timer == nil, "the recompute timer stops when the tracker hides")
f:Show()
ok(h:GetScript("OnUpdate") == nil and not io.open(REPO .. "/Questmeister/RoadRoute.lua"):read("*a"):match("OnUpdate"), "no OnUpdate for the road route")

-- 0.2.7.21: flight legs in the hero
local savedName, savedRealm = UnitName, GetRealmName
UnitName = function() return "Knore" end
GetRealmName = function() return "Forever" end
QUESTMEISTER_DB = nil
crossing = "ok"
here = rpt("WET_MENETHIL")
local trip = qentry(41, "Goldshire job", { obj("Talk to Gryan", "event") }, rpt("ELW_GOLDSHIRE"))
reset()
LS.paint({ trip, bears })
ok(plain(h.line2._text):match("^Menethil Harbor flight master \194\183 35 yd \194\183 then fly to Stormw\105nd %(if known%) \194\183 ~%d+ min \194\183 |cff66707bvia road %(est%.%)|r$"), "flight: master, yards, then fly to (if known), ~min, road tag kept (" .. tostring(plain(h.line2._text)) .. ")")
ok(lastAim and lastAim.map == 1437, "flight: the hero aims toward the departure master first")
ok(alpha(h.arrow) == 1, "flight: the arrow stays bright on a road route")
local taxi = { { "Menethil Harbor, Wetlands", "CURRENT" }, { "Ironforge, Dun Morogh", "REACHABLE" }, { "Stormw\105nd, Elwynn", "REACHABLE" } }
NumTaxiNodes = function() return #taxi end
TaxiNodeGetType = function(i) return taxi[i][2] end
TaxiNodeName = function(i) return taxi[i][1] end
RR.recordTaxi()
reset()
LS.paint({ trip, bears })
ok(plain(h.line2._text):match("then fly to Stormw\105nd \194\183 ~%d+ min") and not plain(h.line2._text):match("%(if known%)"), "flight: a learned destination drops '(if known)' (" .. tostring(plain(h.line2._text)) .. ")")
taxi = { { "Menethil Harbor, Wetlands", "CURRENT" } }
RR.recordTaxi()
reset()
LS.paint({ trip, bears })
ok(not plain(h.line2._text):match("then fly"), "flight: with every flight unlearned, the hero offers no flight (" .. tostring(plain(h.line2._text)) .. ")")
UnitName = savedName
GetRealmName = savedRealm
QUESTMEISTER_DB = nil
here = { map = 1429, x = 0.42, y = 0.50 }
reset()
LS.paint(list)

-- 0.2.7.24: merged flight chain in the hero
UnitName = function() return "Knore" end
GetRealmName = function() return "Forever" end
QUESTMEISTER_DB = nil
crossing = "ok"
here = rpt("WET_MENETHIL_FP")
local chainTrip = qentry(51, "Goldshire job", { obj("Talk to Gryan", "event") }, rpt("ELW_GOLDSHIRE"))
reset()
LS.paint({ chainTrip, bears })
ok(plain(h.line2._text):match("^Menethil Harbor flight master \194\183 right here \194\183 then fly to Stormw\105nd %(if known%) \194\183 ~%d+ min \194\183 |cff66707bvia flight|r$"), "chain: the hero names the final landing of the chain (" .. tostring(plain(h.line2._text)) .. ")")
ok(not plain(h.line2._text):match("Thelsamar") and not plain(h.line2._text):match("Ironforge"), "chain: intermediate landings are not named")
here = rpt("LOC_THELSAMAR_FP")
LS.aimAll()
ok(plain(h.line2._text):match("^Thelsamar flight master \194\183 right here \194\183 then fly to Stormw\105nd"), "chain: at an intermediate landing the hero keeps the chain and names the final stop (" .. tostring(plain(h.line2._text)) .. ")")
here = { map = 1429, x = 0.42, y = 0.50 }
reset()
LS.paint(list)

-- 0.2.7.25: in-flight state
UnitName = function() return "Knore" end
GetRealmName = function() return "Forever" end
QUESTMEISTER_DB = nil
crossing = "ok"
local clock = 1000
GetTime = function() return clock end
local onTaxi = false
UnitOnTaxi = function() return onTaxi end
here = rpt("WET_MENETHIL_FP")
local flyTrip = qentry(61, "Goldshire job", { obj("Talk to Gryan", "event") }, rpt("ELW_GOLDSHIRE"))
reset()
LS.paint({ flyTrip, bears })
f:Show()
local normalLine1 = h.line1._text
ok(not RR.flying() and h.arrow:IsShown(), "before takeoff: normal hero, arrow shown")
local normalThen = LS.thenFs and LS.thenFs._text

-- takeoff with a stop chosen on the flight map
TaxiNodeName = function() return "Ironforge, Dun Morogh" end
RR.noteTaxiChoice(3)
onTaxi = true
LS.aimAll()
ok(RR.flying(), "takeoff: UnitOnTaxi starts the in-flight state")
ok(h.line1._text:match("^Flight time: [%d<]+ min$"), "in flight: line 1 'Flight time: N min' was 'Flying to <Destination> \194\183 ~N min left' (" .. tostring(h.line1._text) .. ")")
ok(h.arrow:IsShown() and alpha(h.arrow) == 1 and h.arrow._w == 25, "0.2.7.31: in flight the hero arrow stays shown at 25 px, full strength")
ok(h.line2._text:match("^|cff66707bThen: ") ~= nil, "in flight: line 2 is the dim 'Then:' step (" .. tostring(h.line2._text) .. ")")
ok(normalThen == nil or h.line2._text:match(normalThen, 1, true) ~= nil, "in flight: the Then text is the hero's next step (" .. tostring(normalThen) .. ")")
ok(not h.line3:IsShown(), "in flight: the why line is hidden")

-- countdown
local t0 = h.line1._text
clock = clock + 90
LS.aimAll()
clock = clock + 100000
LS.aimAll()
ok(h.line1._text == "Flight time: <1 min", "0.2.7.31: countdown never goes below 'Flight time: <1 min' (" .. tostring(h.line1._text) .. ")")
ok(RR.leftText(0) == "<1 min left" and RR.leftText(-50) == "<1 min left" and RR.leftText(59) == "<1 min left" and RR.leftText(150) == "~3 min left" and RR.leftText(60) == "~1 min left", "minutes left text")

clock = 1000 + 60
LS.aimAll()
local mid = h.line1._text
clock = clock + 60
LS.aimAll()
ok(mid ~= h.line1._text and h.line1._text:match("^Flight time: ") ~= nil, "countdown goes down as time passes (" .. tostring(mid) .. " -> " .. tostring(h.line1._text) .. ")")
-- mid-chain stop while still on the taxi is not a landing
here = rpt("LOC_THELSAMAR_FP")
LS.aimAll()
ok(RR.flying() and h.arrow:IsShown(), "0.2.7.31: mid-chain stop while on the taxi: still in flight, arrow shown")

-- landing
onTaxi = false
here = rpt("SW_FP")
LS.aimAll()
ok(not RR.flying(), "landing: the in-flight state ends")
ok(h.arrow:IsShown(), "landing: the arrow is shown again")
ok(h.line1._text == normalLine1, "landing: line 1 is the normal action again (" .. tostring(h.line1._text) .. ")")
ok(not h.line3:IsShown(), "landing: the why line stays hidden (not in the mockup)")
ok(not h.line2._text:match("Then:"), "landing: line 2 is the normal where line (" .. tostring(h.line2._text) .. ")")

-- fallback destination: no choice captured
RR.air.picked, RR.air.pickedAt = nil, nil
reset()
here = rpt("WET_MENETHIL_FP")
LS.paint({ flyTrip, bears })
onTaxi = true
clock = clock + 10
LS.aimAll()
ok(h.line1._text:match("^Flight time: [%d<]+ min$") ~= nil, "0.2.7.31: no chosen stop: flight time title (" .. tostring(h.line1._text) .. ")")
-- a stale choice is not used
onTaxi = false
LS.aimAll()
RR.noteTaxiChoice(2)
clock = clock + 500
onTaxi = true
LS.aimAll()
ok(h.line1._text:match("^Flight time: [%d<]+ min$") ~= nil, "0.2.7.31: a choice older than two minutes is ignored, flight time title")
onTaxi = false
LS.aimAll()
ok(RR.noteTaxiChoice ~= nil and RR.checkFlight ~= nil, "flight state functions exist")
local src = io.open(REPO .. "/Questmeister/RoadRoute.lua"):read("*a")
ok(src:match('hooksecurefunc, "TakeTaxiNode"') and src:match("PLAYER_CONTROL_LOST") and src:match("PLAYER_CONTROL_GAINED") and src:match("UnitOnTaxi"), "detection uses UnitOnTaxi, the control events and the TakeTaxiNode hook")
here = { map = 1429, x = 0.42, y = 0.50 }
reset()
LS.paint(list)

-- 0.2.7.26: "here" never sits next to a nonzero distance
UnitName = function() return "Knore" end
GetRealmName = function() return "Forever" end
QUESTMEISTER_DB = nil
crossing = "ok"
clock = 5000
onTaxi = false
here = rpt("WET_MENETHIL_FP")
reset()
LS.paint({ flyTrip, bears })
f:Show()
onTaxi = true
LS.aimAll()
ok(RR.flying(), "regression: in flight")
onTaxi = false
here = rpt("SW_FP")
LS.aimAll()
ok(not plain(h.line2._text):match("%d yd here"), "regression: after landing no 'yd here' (" .. tostring(plain(h.line2._text)) .. ")")
ok(plain(h.line2._text):match("^%d+ yd  ") ~= nil and not plain(h.line2._text):match("%d yd %a"), "regression: after landing line 2 shows yards then place, no compass ( (" .. tostring(plain(h.line2._text)) .. ")")
-- standing on the aim node of a road route
here = rpt("ELW_GOLDSHIRE")
crossing = "cliff"
reset()
local walkTrip = qentry(62, "Eastvale job", { obj("Talk to someone", "event") }, rpt("ELW_EASTVALE"))
LS.paint({ walkTrip, bears })
LS.aimAll()
ok(not plain(h.line2._text):match("%d yd here"), "regression: standing on a route node shows no 'yd here' (" .. tostring(plain(h.line2._text)) .. ")")
-- route parts drop a "here" compass when the distance is not small
ok(table.concat(H.routeParts({ yards = 646, compass = "here", minutes = 1 }), "|") == "646 yd", "regression: route parts drop the compass word 'here' at 646 yd")
ok(table.concat(H.routeParts({ yards = 646, compass = "NE", minutes = 1 }), "|") == "646 yd NE", "regression: a real compass word is kept")
ok(table.concat(H.routeParts({ yards = 3, compass = "here" }), "|") == "right here", "regression: under 8 yd reads 'right here'")
-- a stale position: the aim is on another map and cannot be placed, so no compass is printed
local savedCompass = NAV.G.compass
NAV.G.compass = function(hh, p) if p.map ~= hh.map then return nil end return savedCompass(hh, p) end
local stale = RR.aimCompass({ map = 9999, x = 0.1, y = 0.1 }, { map = 1453, x = 0.7, y = 0.7 }, nil, nil)
NAV.G.compass = savedCompass
ok(stale == nil, "regression: no compass when the aim cannot be placed on the player's map")
crossing = "ok"
here = { map = 1429, x = 0.42, y = 0.50 }
reset()
LS.paint(list)

-- 0.2.7.27: approved Lodestar v2 mockup, plus line 2 content, the Then line and side-bar clearance
do
    -- point 3: a quest step with no known spot (Collect Gnoam Sprecklesprocket: the drop is
    -- inside The Deadmines and its only spawn has no map point)
    local lostq = qentry(2040, "Underground Assault", { obj("Gnoam Sprecklesprocket: 0/1", "item", 0, 1) }, nil, { place = nil })
    local li = H.build(lostq, nil, here, {})
    ok(li.action == "Collect Gnoam Sprecklesprocket", "dungeon drop hero title (" .. li.action .. ")")
    ok(plain(H.line2(li, here)) == "distance unknown  Kharanos", "no known spot: line 2 reads distance unknown, then the place (" .. plain(H.line2(li, here)) .. ")")
    ok(H.questUnknown(li, here) and not H.questUnknown(info, here), "questUnknown only when no yards can be worked out")
    crossing = "ok"
    H.flagCache = {}
    LS.paint({ lostq, jar, tin })
    ok(plain(h.line2._text):match("distance unknown") ~= nil, "hero line 2 for the dungeon drop (" .. plain(h.line2._text) .. ")")
    ok(alpha(h.arrow) == 0.4 and h.dimmed == true and h.arrow:IsShown(), "0.2.7.31: no known spot (no target) shows the hero arrow dimmed to 0.4")
    LS.paint(list)
    ok(alpha(h.arrow) == 1, "a known spot is bright again")
    ok(not plain(H.line2(info, here)):match("min"), "line 2 has no minutes")
    -- colours: place grey, distance white
    local raw = (function() local l2 = H.line2 end)()
    local hsrc = io.open(REPO .. "/Questmeister/Hero.lua"):read("*a")
    ok(hsrc:match('|cff9aa4af') ~= nil and hsrc:match('|cffe8edf2') ~= nil, "line 2 place is grey and distance white (mockup colours)")

    -- mockup marks: elite + and top-pick star
    local hog = qentry(176, "Wanted: Hogger", { obj("Hogger slain: 0/1", "monster", 0, 1) }, north, { elite = true, starred = true })
    LS.paint({ hog, jar, tin })
    ok(h.line1._text == "Kill Hogger", "Hogger title (" .. tostring(h.line1._text) .. ")")
    ok(h.elite:IsShown() and h.star:IsShown(), "elite + and top-pick star show after the title")
    LS.paint({ qentry(21, "Plain", { obj("Wolf slain: 0/2", "monster", 0, 2) }, north), jar })
    ok(not h.star:IsShown() and not h.elite:IsShown(), "no star or + when the hero is neither top pick nor elite")

    -- point 5: Then line kept, list starts after it, no repeated step
    LS.paint(list)
    ok(not LS.thenFs:IsShown(), "mockup: no Then line")
    local rep = false
    for _, r in ipairs(LS.rows) do
        if r:IsShown() and r.entry == jar then rep = true end
    end
    ok(rep, "mockup: the next step is a list row")
    ok(LS.rows[1].line1._text ~= nil and not LS.rows[1].line2:IsShown(), "list rows are one line")
    ok(LS.rows[2].entry == tin and LS.rows[2].glyph:IsShown(), "turn-in list row shows its check glyph")
    local q2 = qentry(20, "Kobolds", { obj("Kobold Vermin slain: 0/3", "monster", 0, 3) }, north)
    LS.paint({ bears, tin, q2 })
    ok(LS.rows[2].entry == q2 and not LS.rows[2].glyph:IsShown(), "questing list row hides the half-disc glyph (" .. tostring(LS.rows[2].entry and LS.rows[2].entry.qid) .. ")")
    local c1 = LS.rows[1].line1._tc
    ok(c1 and not (near(c1[1], 0.7216) and near(c1[3], 1.0) and near(c1[2], 0.6510)), "questing list row text is not violet")

    -- fitText: whole words only
    local fs = h.line2
    fs.GetStringWidth = function(self) return #tostring(self._text) * 6 end
    local t = LS.fitText(fs, "Talk to Prospector Remtravel to start the escort", 120)
    ok(t:sub(-3) == "..." and not t:match("Remtr%.%.%."), "fitText cuts between words (" .. t .. ")")
    fs.GetStringWidth = nil

    -- point 7: side action bar clearance, read only
    local moved = {}
    MultiBarRight = {
        IsVisible = function() return true end,
        GetLeft = function() return 230 end, GetRight = function() return 270 end,
        GetTop = function() return 600 end, GetBottom = function() return 100 end,
        SetPoint = function() moved[#moved + 1] = true end,
    }
    f.GetRight = function() return 256 end
    f.GetLeft = function() return 0 end
    f.GetTop = function() return 500 end
    f.GetBottom = function() return 400 end
    LS.anchor(f)
    local _, _, _, ax = f:GetPoint(1)
    ok(type(ax) == "number" and ax <= -(256 - (230 - 6)), "panel moves left to clear the right action bar by 6 px (" .. tostring(ax) .. ")")
    ok(#moved == 0, "the action bar frame is never written")
    MultiBarRight = nil
    f.GetRight, f.GetLeft, f.GetTop, f.GetBottom = nil, nil, nil, nil
    LS.anchor(f)
end

-- Source rules
local src = io.open(REPO .. "/Questmeister/Lodestar.lua"):read("*a") .. io.open(REPO .. "/Questmeister/Hero.lua"):read("*a")
ok(not src:match('SetScript%("OnUpdate"') and not src:match("HookScript%(\"OnUpdate\""), "no OnUpdate in the hero code")
ok(not src:match("GetWorldMap") and not src:match("WorldMapFrame"), "never opens the world map")
ok(not src:match("Shortest" .. "Path.-Navigate"), "no outside router code in the hero")

-- 0.2.7.31: flight title wording, width fit in every hero state, hero arrow kept in flight
do
    local flyTrip2 = qentry(61, "Goldshire job", { obj("Talk to Gryan", "event") }, rpt("ELW_GOLDSHIRE"))
    reset()
    here = rpt("WET_MENETHIL_FP")
    LS.paint({ flyTrip2, bears })
    f:Show()
    TaxiNodeName = function() return "Ironforge, Dun Morogh" end
    RR.noteTaxiChoice(3)
    onTaxi = true
    LS.aimAll()
    ok(RR.flying(), "0.2.7.31: in flight for the width checks")
    local fp = RR.flightDestPoint and RR.flightDestPoint()
    ok(fp ~= nil and type(fp.map) == "number", "0.2.7.31: flight destination resolves to a map point (" .. tostring(fp and fp.map) .. ")")
    ok(h.arrow:IsShown() and h.arrow._w == 25 and h.arrow._tex == "Interface\\Minimap\\MinimapArrow", "0.2.7.31: flight arrow shown, 25 px, minimap arrow texture")
    local vr, vg, vb = h.arrow:GetVertexColor()
    ok(math.abs(vr - 0.784) < 0.01 and math.abs(vb - 1.0) < 0.01, "0.2.7.31: flight arrow is pale #C8D4FF")
    ok(alpha(h.arrow) == 1, "0.2.7.31: flight arrow alpha is 1 when a target is known (" .. tostring(alpha(h.arrow)) .. ")")
    LS.paint({ flyTrip2, bears })
    ok(h.line1._text:match("^Flight time: ") ~= nil, "0.2.7.31: a full repaint while flying keeps the flight title (" .. tostring(h.line1._text) .. ")")
    ok(h.arrow:IsShown(), "0.2.7.31: a full repaint while flying keeps the arrow shown")
    local savedSecs = RR.air.secs
    RR.air.secs = nil
    LS.aimAll()
    ok(h.line1._text == "Flight time: unknown", "0.2.7.31: unknown flight time reads 'Flight time: unknown' (" .. tostring(h.line1._text) .. ")")
    RR.air.secs = savedSecs
    LS.aimAll()
    local function stubW(self) return #(tostring(self._text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) * 6 end
    h.line1.GetStringWidth = stubW
    h.line2.GetStringWidth = stubW
    h.line2:SetText("|cff66707bThen: Collect Gnoam Sprecklesprocket|r")
    LS.fitHeroLine2()
    local l2 = tostring(h.line2:GetText())
    local w2 = stubW(h.line2)
    local lim2 = LS.W - LS.HERO_TEXT_X - 6
    ok(w2 <= lim2 and l2:match("%.%.%.") ~= nil, "0.2.7.31: flight line 2 is cut with ... inside the width (" .. w2 .. " of " .. lim2 .. ", " .. l2 .. ")")
    LS.fitHeroTitle("Collect a very long objective name that cannot possibly fit the hero title width", flyTrip2)
    local t1 = tostring(h.line1:GetText())
    ok(stubW(h.line1) <= LS.heroTitleMaxW(flyTrip2) and t1:sub(-3) == "...", "0.2.7.31: a long title is cut by characters with ... (" .. t1 .. ")")
    h.line1.GetStringWidth = nil
    h.line2.GetStringWidth = nil
    onTaxi = false
    LS.aimAll()
    ok(not RR.flying() and h.arrow:IsShown(), "0.2.7.31: after landing the arrow is shown")
    local lostq2 = qentry(2040, "Underground Assault", { obj("Gnoam Sprecklesprocket: 0/1", "item", 0, 1) }, nil, { place = nil })
    LS.paint({ bears, lostq2, jar })
    local blank
    for _, rr in ipairs(LS.rows) do if rr.entry == lostq2 then blank = tostring(rr.yards._text) end end
    ok(blank == "", "dungeon drop row with no map point shows no distance (" .. tostring(blank) .. ")")
end

-- Objective verbs follow the objective text (crate and delivery objectives are not kills).
ok(act(obj("Waylaid Crates filled: 0/3", "monster", 0, 3)):match("^Fill Waylaid Crates") ~= nil,
   "a crate-fill objective says Fill, not Kill (" .. act(obj("Waylaid Crates filled: 0/3", "monster", 0, 3)) .. ")")
ok(act(obj("Stocked Crate delivered: 1/3", "monster", 1, 3)):match("^Deliver") ~= nil, "a delivered objective says Deliver (" .. act(obj("Stocked Crate delivered: 1/3", "monster", 1, 3)) .. ")")
ok(act(obj("Kobold Worker slain: 2/8", "monster", 2, 8)) == "Kill Kobold Worker 2/8", "a slain objective still says Kill")
ok(H.textVerb("rough quarry chunk: 2/8") == nil, "plain item text keeps the type's verb")
io.write(string.format("%d passed, %d failed\n", passed, failed))
if failed > 0 then os.exit(1) end
