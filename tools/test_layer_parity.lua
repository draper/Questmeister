-- World map and minimap share one route. Also checks canvas resize, scale, swap,
-- a high-strata overlay, and drawing past the shown zone.
-- Usage: lua5.1 tools/test_layer_parity.lua <repo>

local REPO = arg[1] or "."
local now = 1000
local frames = {}
local timers = {}
local tickers = {}
local chatLog = {}
local buildStr = "71309"
local pos = { map = 1429, mx = 0.42, my = 0.65, uy = 1300, ux = 1260, uz = 45.2, inst = 0 }
local zoneName, subName = "Elwynn Forest", "Goldshire"
local swim, fly, mount, closed = false, nil, false, false
-- fly is nil: IsFlying is left unset to match a client that does not expose it.

local function dummy()
    return nil
end

local function newObj(objType)
    local o = {
        _scripts = {}, _events = {}, _shown = false, _w = 100, _h = 100,
        _text = "", _checked = false, _name = nil, _level = 5, _parent = nil,
    }
    local names = {
        "SetParent", "SetPoint", "ClearAllPoints", "SetFrameStrata", "SetFrameLevel",
        "SetMovable", "SetClampedToScreen", "EnableMouse", "RegisterForDrag", "SetSize",
        "SetWidth", "SetHeight", "SetScale", "SetAlpha", "SetAllPoints", "SetID",
        "SetJustifyH", "SetJustifyV", "SetFontObject", "SetTextColor", "SetVertexColor",
        "SetTexCoord", "SetTexture", "SetColorTexture", "SetSnapToPixelGrid", "SetShown",
        "Raise", "Lower", "SetResizable", "SetMinResize", "SetMaxResize", "SetHitRectInsets",
        "RegisterForClicks", "SetNormalTexture", "SetPushedTexture", "SetHighlightTexture",
        "SetDisabledTexture", "SetNormalFontObject", "SetHighlightFontObject",
        "SetScript", "HookScript", "GetScript", "RegisterEvent", "UnregisterEvent",
        "Show", "Hide", "IsShown", "IsVisible", "GetWidth", "GetHeight", "GetSize",
        "GetText", "SetText", "SetChecked", "GetChecked", "GetStringHeight", "GetStringWidth",
        "GetFrameLevel", "GetEffectiveScale", "GetScale", "GetCenter", "GetName",
        "GetObjectType", "GetNumRegions", "GetRegions", "GetVerticalScroll",
        "GetVerticalScrollRange", "GetMinMaxValues", "GetValue", "GetParent", "GetTexture",
        "GetMapID", "CreateFontString", "CreateTexture", "CreateLine", "GetCanvas",
        "Cancel", "SetFrameStrata", "EnableKeyboard", "SetOwner", "AddLine",
    }
    for _, m in ipairs(names) do
        if o[m] == nil then
            o[m] = dummy
        end
    end
    o.SetScript = function(self, what, fn) self._scripts[what] = fn end
    o.HookScript = function(self, what, fn)
        local key = "hook" .. what
        local prev = self._scripts[key]
        self._scripts[key] = prev and function(...) prev(...); fn(...) end or fn
    end
    o.GetScript = function(self, what) return self._scripts[what] end
    o.RegisterEvent = function(self, e) self._events[e] = true end
    o.UnregisterEvent = function(self, e) self._events[e] = nil end
    o.Show = function(self) self._shown = true end
    o.Hide = function(self) self._shown = false end
    o.IsShown = function(self) return self._shown end
    o.IsVisible = function(self) return self._shown end
    o.SetShown = function(self, v) self._shown = not not v end
    o.GetWidth = function(self) return self._w end
    o.GetHeight = function(self) return self._h end
    o.GetSize = function(self) return self._w, self._h end
    o.SetWidth = function(self, v) self._w = v end
    o.SetHeight = function(self, v) self._h = v end
    o.SetSize = function(self, w, h) self._w, self._h = w, h end
    o.SetText = function(self, t) self._text = t end
    o.GetText = function(self) return self._text end
    o.SetChecked = function(self, v) self._checked = v and true or false end
    o.GetChecked = function(self) return self._checked end
    o.GetStringHeight = function() return 12 end
    o.GetStringWidth = function() return 50 end
    o.SetFrameLevel = function(self, n) self._level = n end
    o.GetFrameLevel = function(self) return self._level or 5 end
    o.GetEffectiveScale = function() return 1 end
    o.GetScale = function() return 1 end
    o.GetCenter = function() return 50, 50 end
    o.GetName = function(self) return self._name end
    o.GetObjectType = function() return objType end
    o.GetNumRegions = function() return 0 end
    o.GetRegions = function() return nil end
    o.GetVerticalScroll = function() return 0 end
    o.GetVerticalScrollRange = function() return 0 end
    o.GetMinMaxValues = function() return 0, 1 end
    o.GetValue = function() return 0 end
    o.SetParent = function(self, p) self._parent = p end
    o.GetParent = function(self) return self._parent or UIParent end
    o.GetTexture = function() return nil end
    o.GetMapID = function() return pos.map end
    o.CreateFontString = function() return newObj("FontString") end
    o.CreateTexture = function() return newObj("Texture") end
    o.CreateLine = function() return newObj("Line") end
    o._kids = {}
    o._regions = {}
    o._strata = "MEDIUM"
    o._alpha = 1
    o.SetFrameStrata = function(self, s) self._strata = s end
    o.GetFrameStrata = function(self) return self._strata or "MEDIUM" end
    o.GetAlpha = function(self) return self._alpha or 1 end
    o.SetAlpha = function(self, a) self._alpha = a end
    o.IsForbidden = function() return false end
    o.GetRect = function(self)
        return 0, 0, self._w or 0, self._h or 0
    end
    o.GetObjectType = function(self) return self._type or "Frame" end
    o.GetChildren = function(self) return unpack(self._kids) end
    o.GetRegions = function(self) return unpack(self._regions) end
    o.SetParent = function(self, p)
        if self._parent and self._parent._kids then
            for i, k in ipairs(self._parent._kids) do
                if k == self then
                    table.remove(self._parent._kids, i)
                    break
                end
            end
        end
        self._parent = p
        if p and p._kids then
            p._kids[#p._kids + 1] = self
        end
    end
    o.CreateTexture = function(self)
        local t = newObj("Texture")
        t._parent = self
        t._shown = true
        t._type = "Texture"
        self._regions[#self._regions + 1] = t
        return t
    end
    o.GetCanvas = function(self)
        if not self._canvas then
            self._canvas = newObj("Frame")
            self._canvas:SetParent(self)
            self._canvas:SetSize(800, 600)
            self._canvas:Show()
        end
        return self._canvas
    end
    o.SetMultiLine = function(self, v) self._multi = v end
    o.SetAutoFocus = function(self, v) self._focus = v end
    o.HighlightText = function(self) self._hi = true end
    o.EnableKeyboard = function(self) self._key = true end
    o.Cancel = function() end
    return o
end

function CreateFrame(objType, name, parent)
    local f = newObj(objType)
    f._name = name
    f:SetParent(parent)
    frames[#frames + 1] = f
    if name then
        _G[name] = f
    end
    return f
end

local function fire(event, ...)
    for _, f in ipairs(frames) do
        if f._events[event] and f._scripts.OnEvent then
            f._scripts.OnEvent(f, event, ...)
        end
    end
end

local function runDue()
    local due = timers
    timers = {}
    for _, item in ipairs(due) do
        if not item.cancelled then
            item.fn()
        end
    end
    local keep = {}
    for _, tk in ipairs(tickers) do
        if not tk.cancelled then
            tk.fn()
            keep[#keep + 1] = tk
        end
    end
    tickers = keep
end

function advance(sec, steps)
    steps = steps or 1
    for _ = 1, steps do
        now = now + sec
        runDue()
    end
end

UIParent = newObj("Frame")
Minimap = newObj("Frame")
WorldMapFrame = newObj("Frame")
GameTooltip = newObj("GameTooltip")
ChatFontNormal = {}
UISpecialFrames = {}
SlashCmdList = {}
DEFAULT_CHAT_FRAME = {
    AddMessage = function(_, msg)
        chatLog[#chatLog + 1] = msg
    end,
}

C_Timer = {
    After = function(_, fn)
        timers[#timers + 1] = { fn = fn, cancelled = false }
    end,
    NewTicker = function(_, fn)
        local tk = { fn = fn, cancelled = false }
        tickers[#tickers + 1] = tk
        return {
            Cancel = function()
                tk.cancelled = true
            end,
        }
    end,
}

C_AddOns = {
    GetAddOnMetadata = function(name, field)
        if field == "Version" then
            return (name == "Questmeister") and "0.2.3" or "0.7.0-dev"
        end
    end,
}

C_QuestLog = {
    GetNumQuestLogEntries = function() return 2 end,
    GetInfo = function(i)
        if i == 1 then return { isHeader = true, title = "Elwynn Forest" } end
        return { questID = 33, title = "Wolves Across the Border", level = 2, isHeader = false }
    end,
    GetQuestObjectives = function() return { { text = "Diseased Timber Wolf slain: 3/8", type = "monster", finished = false, numFulfilled = 3, numRequired = 8 } } end,
    IsComplete = function() return false end,
    GetAllCompletedQuestIDs = function() return { 7, 783 } end,
}

C_Map = {
    GetBestMapForUnit = function() return pos.map end,
    GetPlayerMapPosition = function()
        return { x = pos.mx, y = pos.my, GetXY = function(s) return s.x, s.y end }
    end,
    GetMapInfo = function(m) return { mapID = m, name = "Elwynn Forest", mapType = 3, parentMapID = 1415 } end,
    GetWorldPosFromMapPos = function(m, v)
        if m == 9999 then
            return nil
        end
        local W, H = 3000, 2000
        if m == 1437 then
            W, H = 4115, 2743 -- stub size of the Wetlands map in yards
        end
        -- one world position per map (offset), so zones do not overlap in the stub
        return 0, { x = v.x * W + m * 100000, y = v.y * H, GetXY = function(s) return s.x, s.y end }
    end,
    GetMapPosFromWorldPos = function(c, w, m)
        return m, { GetXY = function() return w.x / 3000, w.y / 2000 end }
    end,
}

function CreateVector2D(x, y) return { x = x, y = y, GetXY = function(s) return s.x, s.y end } end
function hooksecurefunc() end
function strtrim(s, chars)   -- WoW: strtrim(str, chars) trims the characters in chars (default whitespace)
    s = tostring(s or "")
    local set = "%s"
    if chars ~= nil then
        set = "[" .. (tostring(chars):gsub("[%^%]%-%%]", "%%%0")) .. "]"
    end
    return (s:match("^" .. set .. "*(.-)" .. set .. "*$"))
end
function GetBuildInfo() return "1.60.1", buildStr, "Dec 5 2026", 16001 end
function UnitName() return "Knore" end
function GetRealmName() return "Forever" end
function UnitClass() return "Shaman", "SHAMAN", 7 end
function UnitRace() return "Dwarf", "Dwarf" end
function UnitLevel() return 25 end
function UnitSex() return 2 end
function UnitFactionGroup() return "Alliance", "Alliance" end
function UnitXP() return 1000 end
function UnitXPMax() return 31700 end
function GetXPExhaustion() return nil end
function UnitIsConnected() return true end
function UnitIsDeadOrGhost() return false end
function UnitHealth() return 100 end
function UnitHealthMax() return 100 end
function UnitPower() return 50 end
function UnitPowerMax() return 50 end
function GetMoney() return 123456 end
function GetZoneText() return zoneName end
function GetRealZoneText() return zoneName end
function GetSubZoneText() return subName end
function GetMinimapZoneText() return subName end
function IsResting() return false end
function InCombatLockdown() return false end
function IsShiftKeyDown() return false end
function GetTime() return now end
function GetNumSkillLines() return 0 end
function GetNumFactions() return 0 end
function GetInventoryItemLink() return nil end
function GetInventoryItemID() return nil end
function GetAverageItemLevel() return 20, 20 end
function GetCursorPosition() return 0, 0 end
function ShowUIPanel(f) f:Show() end
function UnitGUID() return "Player-1-0001" end
function UnitPosition(unit)
    return pos.uy, pos.ux, pos.uz, pos.inst
end
function IsSwimming() return swim end
function IsMounted() return mount end
-- IsFlying is left unset on purpose (classic clients may not expose it).
_G["Is" .. "In" .. "doors"] = function() return closed end

tinsert = table.insert
tremove = table.remove
INVSLOT_FIRST_EQUIPPED, INVSLOT_LAST_EQUIPPED = 1, 19
function GetMaxPlayerLevel() return 60 end
function GetQuestDifficultyColor() return { r = 1, g = 1, b = 0 } end
function GetFactionInfoByID() return nil end
function GetFactionInfo() return nil end
function GetItemInfo() return nil end
function GetQuestLogSelection() return 0 end
function GetNumTalentTabs() return 0 end
function CanDualWield() return false end
GameFontNormal, GameFontNormalLarge, GameFontHighlightSmall = {}, {}, {}
C_SkillInfo, C_Reputation, C_Item = {}, {}, {}
print = function(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
    chatLog[#chatLog + 1] = table.concat(parts, " ")
end
time = function() return now end
date = os.date

local function tocFiles(toc)
    local list = {}
    for line in io.lines(toc) do
        line = line:gsub("\r", "")
        if line ~= "" and not line:match("^#") then
            list[#list + 1] = line
        end
    end
    return list
end

local function loadAddon(folder, files, addonName)
    local ns = {}
    for _, f in ipairs(files) do
        local chunk, err = loadfile(folder .. "/" .. f)
        if not chunk then
            error(err)
        end
        chunk(addonName, ns)
    end
    return ns
end


local onTaxi = false
function UnitOnTaxi() return onTaxi end
function GetCVar() return nil end

Minimap.GetZoom = function() return 0 end
Minimap:SetSize(140, 140)
WorldMapFrame.GetPinFrameLevelsManager = function()
    return {
        GetValidFrameLevel = function(_, key)
            if key == "PIN_FRAME_LEVEL_MAP_EXPLORATION" then
                return 2002
            end
            return 0
        end,
    }
end
WorldMapFrame.OnMapChanged = function() end

QUESTMEISTER_DB = nil
local qm = loadAddon(REPO .. "/Questmeister", tocFiles(REPO .. "/Questmeister/Questmeister.toc"), "Questmeister")
fire("ADDON_LOADED", "Questmeister")
fire("PLAYER_LOGIN")

local G = qm.NAV.G
local PK = qm.NAV.PK
assert(type(PK.drawMode) == "function" and type(PK.topArt) == "function", "map drawing helpers loaded")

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

local function rank(strata, level)
    return (PK.RANK[strata] or 0) * 100000 + (level or 0)
end

local function shownDots()
    local n = 0
    for _, d in ipairs(PK.dots or {}) do
        if d.core and d.core:IsShown() then
            n = n + 1
        end
    end
    return n
end

WorldMapFrame:Show()
WorldMapFrame:SetSize(800, 600)
local view = CreateFrame("Frame", "MapScroll", WorldMapFrame)
view:SetSize(800, 600)
view:Show()
view:SetFrameStrata("MEDIUM")
view:SetFrameLevel(1)
WorldMapFrame.ScrollContainer = view
local canvas = WorldMapFrame:GetCanvas()
canvas:SetSize(800, 600)
canvas:Show()
canvas:SetFrameStrata("MEDIUM")
canvas:SetFrameLevel(5)


local Route = qm.NAV.Route
local RL = qm.NAV.RL
local MM = qm.NAV.MM
assert(Route and RL, "route and route layer loaded")

local function samePoints(a, b)
    a, b = a or {}, b or {}
    if #a ~= #b then
        return false
    end
    for i = 1, #a do
        local p, q = a[i], b[i]
        if p ~= q and not (p and q and p.map == q.map and p.x == q.x and p.y == q.y) then
            return false
        end
    end
    return true
end

pos.map, pos.mx, pos.my = 1429, 0.42, 0.65
G.Start({ { map = 1429, x = 0.55, y = 0.62, title = "Goldshire", verb = "quest" } }, { num = 1, title = "walk", qid = 33 })
ok(type(G.st.route) == "table", "a guided walk builds a route object")
local walkMap = G.PathFor(1)
local walkRoute = Route.RemainingPoints(G.st.route, false)
ok(samePoints(walkMap, walkRoute), "world-map points are the route's remaining points")
MM.update()
ok(samePoints(MM.sample, walkRoute), "minimap consumes the same walk points")
ok(Route.Drawable(G.st.route.legs[1], false) == true, "the walk leg is drawable")

-- Walk only as far as the flight master.
G.Start({
    { map = 1429, x = 0.43, y = 0.66, title = "Flight master", verb = "flightstart", fly = true, arrive = 30 },
    { map = 1431, x = 0.50, y = 0.50, title = "Landing", verb = "fly", fly = true, arrive = 60 },
    { map = 1431, x = 0.55, y = 0.52, title = "Town" },
}, { num = 1, title = "to master" })
local fm = G.PathFor(1)
local fmRoute = Route.RemainingPoints(G.st.route, false)
ok(samePoints(fm, fmRoute), "walk-to-master points match on the route")
ok(#fm >= 1 and fm[#fm].verb == "flightstart", "the list ends at the flight master")
local landed = false
for i = 1, #fm do
    if fm[i].verb == "fly" then
        landed = true
    end
end
ok(not landed, "the landing is not drawn on the walk to the master")
MM.update()
ok(samePoints(MM.sample, fmRoute), "minimap stops at the same flight master")

G.st.idx = 2
G.planLeg()
ok(G.st.route.legs[1].mode == "flight", "the active leg is the flight")
ok(#G.st.route.legs[1].pts >= 2, "the flight leg keeps start and end geometry")
local flightMap = G.PathFor(1)
ok(#flightMap == 0, "world map draws nothing on the flight")
ok(#Route.RemainingPoints(G.st.route, false) == 0, "route draw list is empty on the flight")
MM.update()
ok(#(MM.sample or {}) == 0, "minimap draws nothing on the flight")

onTaxi = true
ok(Route.Drawable(G.st.route.legs[1], true) == false, "taxi is not drawable")
ok(#G.PathFor(1) == 0, "world map draws nothing while on a taxi")
MM.update()
ok(#(MM.sample or {}) == 0, "minimap draws nothing while on a taxi")
onTaxi = false

-- Stale picker list, live guide: both maps still follow the guide.
G.Start({ { map = 1429, x = 0.55, y = 0.62, title = "Goldshire", verb = "quest" } }, { num = 1, title = "live", qid = 33 })
PK.cands = { { label = "old", stops = { { map = 1429, x = 0.2, y = 0.2, title = "old" } } } }
PK.chosen = 1
PK.target = { qid = 1, title = "old", stage = "quest" }
PK.sel = { qid = 99, title = "other" }
ok(PK.drawMode() == "live", "a stale pick with a live guide stays in live mode")
PK.Draw()
ok((PK.stat and PK.stat.placed or 0) > 0, "the world map still places dots")
MM.update()
ok(samePoints(G.PathFor(1), Route.RemainingPoints(G.st.route, false)), "stale pick does not change the shared point list")
ok(samePoints(MM.sample, G.PathFor(1)), "minimap matches that list")

-- Rollback: v2 off clears the route object and the legacy path still draws.
QUESTMEISTER_DB.settings.navRouteV2 = false
G.syncRoute()
ok(G.st.route == nil, "routev2 off drops the shared route")
local legacy = G.PathFor(1)
ok(type(legacy) == "table" and #legacy >= 1, "legacy path still returns points")
MM.update()
ok(type(MM.sample) == "table" and #MM.sample >= 1, "legacy minimap still has points")
QUESTMEISTER_DB.settings.navRouteV2 = true
G.syncRoute()
ok(type(G.st.route) == "table", "routev2 on builds the shared route again")

-- Canvas resize, scale, and swap. Hooks are installed independently.
function hooksecurefunc(obj, method, fn)
    if type(obj) ~= "table" then
        return
    end
    local prev = obj[method]
    obj[method] = function(...)
        if type(prev) == "function" then
            prev(...)
        end
        fn(...)
    end
end
RL.hookedSize = nil
RL.hookedScale = nil
WorldMapFrame.OnSizeChanged = function() end
WorldMapFrame.OnCanvasScaleChanged = function() end
RL.Attach(WorldMapFrame)
ok(RL.hookedSize == true and RL.hookedScale == true, "size and scale hooks install separately")

canvas:SetSize(640, 400)
PK.artDirty = true
PK.Draw()
local surface = RL.GetSurface()
ok(surface.w == 640 and surface.h == 400, "a resized canvas is read on the next draw (" .. tostring(surface.w) .. "x" .. tostring(surface.h) .. ")")

canvas._scale = 2
canvas.GetEffectiveScale = function(self) return self._scale or 1 end
PK.artDirty = false
RL.artDirty = false
WorldMapFrame:OnCanvasScaleChanged()
surface = RL.GetSurface()
ok(surface.scale == 2, "a canvas scale change is read on redraw (" .. tostring(surface.scale) .. ")")

local canvas2 = CreateFrame("Frame", "CanvasSwap", WorldMapFrame)
canvas2:SetSize(700, 500)
canvas2:Show()
canvas2:SetFrameStrata("MEDIUM")
canvas2.GetEffectiveScale = function() return 1 end
WorldMapFrame.GetCanvas = function() return canvas2 end
PK.artDirty = true
PK.Draw()
ok(PK.frame:GetParent() == canvas2, "a swapped canvas reparents the route layer")
ok(RL.GetSurface().w == 700 and RL.GetSurface().h == 500, "the new canvas size is used")

-- High-strata overlay inside the scroll area ends below the route layer.
WorldMapFrame.GetCanvas = function() return canvas end
canvas:SetSize(800, 600)
canvas:Show()
PK.frame:SetParent(canvas)
local overlay = CreateFrame("Frame", "CustomOverlay", view)
overlay:SetSize(800, 600)
overlay:Show()
overlay:SetFrameStrata("HIGH")
overlay:SetFrameLevel(40)
local tex = overlay:CreateTexture()
tex:SetSize(800, 600)
tex:Show()
PK.artDirty = true
RL.artDirty = true
PK.layer()
ok(PK.art and PK.art.strata == "HIGH", "the overlay is the measured art")
ok(PK.frame:GetFrameStrata() == "HIGH", "the route layer matches the overlay strata")
ok(PK.frame:GetFrameLevel() > 40, "the overlay sits below the route layer (" .. tostring(PK.frame:GetFrameLevel()) .. ")")

-- A point past 0..1 but inside the stitch window is still drawn.
G.Start({ { map = 1429, x = 0.50, y = 0.50, title = "near" } }, { num = 1, title = "stitch" })
G.st.path = {
    { map = 1429, x = 0.42, y = 0.65 },
    { map = 1429, x = 1.4, y = 0.50 },
}
G.st.pi = 1
G.st.how = "direct"
G.st.stops[1].verb = "quest"
G.syncRoute()
PK.Draw()
ok((PK.stat and PK.stat.pieces or 0) >= 1, "a point at 1.4 is kept inside the stitch window")
ok((PK.stat and PK.stat.placed or 0) > 0, "stitched past-zone drawing places dots")
local far = PK.clipPieces({ { x = 0.2, y = 0.5 }, { x = 3, y = 0.5 } }, RL.STITCH_MIN, RL.STITCH_MAX)
local farX = far[1] and far[1][#far[1]] and far[1][#far[1]].x
ok(#far >= 1 and farX and farX <= RL.STITCH_MAX + 0.001, "a point beyond the stitch window is clipped to it (" .. tostring(farX) .. ")")

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then
    os.exit(1)
end
