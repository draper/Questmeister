-- Stubbed Lua 5.1 test for Questmeister 0.2.7.0: where a route starts, and how its first dots look.
-- Two reports from Ed's world-map screenshots in Elwynn Forest:
--   A: on the east road east of Goldshire at about 45, 66, facing east; the pin is further east at about 52, 67.
--      The dots began up and left of the player (toward Goldshire), then made a sharp hairpin and ran east.
--   B: between Goldshire and Northshire at about 42, 62, west of the stream; the pin is at about 49, 57.
--      The route began with three dim dots to the south and east, then ran northeast to the pin.
-- Checks, for both cases and for a grid of nearby standing points: the first drawn dot is close to the
-- player and ahead of them (toward the goal), no turn of more than 120 degrees in the first dots, and no
-- dark or dim dot is drawn to the rear of the player. The dots come from Picker.placeDots on a canvas
-- of 1000 x 667 px, the same sampler the world map uses. No game client; the zone size is a stub (3000 x 2000 yd).
-- Usage: lua5.1 tools/test_route_start.lua <repo>


local REPO = arg[1] or "."
local now = 1000
local frames = {}
local timers = {}
local tickers = {}
local chatLog = {}
local buildStr = "71542"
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
        _text = "", _checked = false, _name = nil,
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
    o.GetFrameLevel = function() return 5 end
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
    o.GetParent = function() return UIParent end
    o.GetTexture = function() return nil end
    o.GetMapID = function() return 1429 end
    o.CreateFontString = function() return newObj("FontString") end
    o.CreateTexture = function() return newObj("Texture") end
    o.CreateLine = function() return newObj("Line") end
    o.GetCanvas = function(self)
        self._canvas = self._canvas or newObj("Frame")
        return self._canvas
    end
    o.Cancel = function() end
    return o
end

function CreateFrame(objType, name, parent)
    local f = newObj(objType)
    f._name = name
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
function print(...) end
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

QUESTMEISTER_DB = nil
local qm = loadAddon(REPO .. "/Questmeister", tocFiles(REPO .. "/Questmeister/Questmeister.toc"), "Questmeister")
fire("ADDON_LOADED", "Questmeister")
fire("PLAYER_LOGIN")
-- Do not flush the login C_Timer.After yet; tests drive CheckClient directly first
-- so the once-per-session flag stays clear. The delayed check is flushed later.


local G = qm.NAV.G
local PK = qm.NAV.PK
assert(type(G) == "table" and type(G.plan) == "function", "Guide planner is missing")
assert(type(PK) == "table" and type(PK.placeDots) == "function", "Picker dot sampler is missing")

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

local YX, YY = 3000, 2000           -- stub yards across the zone map
local CW, CH = 1000, 667            -- canvas px
local function pt(x, y) return { map = 1429, x = x / 100, y = y / 100 } end
local function keyOf(p)
    for _, n in ipairs(G.graph().list) do
        if n.map == p.map and math.abs(n.x - p.x) < 1e-6 and math.abs(n.y - p.y) < 1e-6 then return n.key end
    end
end
local function keysOf(path)
    local keys = {}
    for _, p in ipairs(path) do keys[#keys + 1] = keyOf(p) or "goal" end
    return table.concat(keys, ">")
end
local function heading(ax, ay, bx, by) return math.deg(math.atan2((bx - ax) * YX, -(by - ay) * YY)) % 360 end
local function turnOf(a, b) local d = math.abs(a - b) % 360; return d > 180 and 360 - d or d end

-- Plan from `from` to `goal`, sample the dots as the map draws them, and measure.
local function measure(fx, fy, gx, gy)
    local from, goal = pt(fx, fy), pt(gx, gy)
    local path, how = G.plan(from, goal)
    local pts = { { x = from.x, y = from.y } }
    for _, p in ipairs(path) do pts[#pts + 1] = { x = p.x, y = p.y } end
    local dots = PK.placeDots(pts, CW, CH, true)
    local r = { path = path, how = how, dots = dots, keys = keysOf(path), maxTurn = 0, rearDots = 0, dimRear = 0, dimMin = 1, ringMin = 1 }
    local gh = heading(from.x, from.y, goal.x, goal.y)
    local first = dots[1]
    if first then
        local dx, dy = (first.x - from.x) * YX, (first.y - from.y) * YY
        r.firstYd = math.sqrt(dx * dx + dy * dy)
        r.firstOff = turnOf(heading(from.x, from.y, first.x, first.y), gh)
    end
    -- turns along player, dot 1 ... dot 6
    local chain = { { x = from.x, y = from.y } }
    for k = 1, math.min(#dots, 6) do chain[#chain + 1] = dots[k] end
    for k = 3, #chain do
        local a = heading(chain[k - 2].x, chain[k - 2].y, chain[k - 1].x, chain[k - 1].y)
        local b = heading(chain[k - 1].x, chain[k - 1].y, chain[k].x, chain[k].y)
        r.maxTurn = math.max(r.maxTurn, turnOf(a, b))
    end
    -- dots to the rear: the first three dots must not lie at the back of the player, seen from the goal
    local gx2, gy2 = (goal.x - from.x) * YX, (goal.y - from.y) * YY
    for k = 1, math.min(#dots, 3) do
        local d = dots[k]
        local dx, dy = (d.x - from.x) * YX, (d.y - from.y) * YY
        if dx * gx2 + dy * gy2 <= 0 then
            r.rearDots = r.rearDots + 1
            if d.alpha < 0.99 then
                r.dimRear = r.dimRear + 1
            end
        end
    end
    for k = 1, math.min(#dots, 3) do
        r.dimMin = math.min(r.dimMin, dots[k].alpha)
        r.ringMin = math.min(r.ringMin, PK.ringAlpha(dots[k].alpha))
    end
    return r
end

local function report(tag, r)
    io.write(string.format("%s: %s | first dot %.0f yd, %.0f deg off the goal | max early turn %.0f deg | rear dots %d | min fill %.2f min ring %.2f\n",
        tag, r.keys, r.firstYd or -1, r.firstOff or -1, r.maxTurn, r.rearDots, r.dimMin, r.ringMin))
end

local function checkCase(tag, fx, fy, gx, gy)
    local r = measure(fx, fy, gx, gy)
    report(tag, r)
    ok(#r.dots >= 2, tag .. ": the route draws dots")
    ok(r.firstYd and r.firstYd <= 80, string.format("%s: the first dot is close to the player (%.0f yd)", tag, r.firstYd or -1))
    ok(r.firstOff and r.firstOff <= 90, string.format("%s: the first dot is ahead, toward the goal (%.0f deg off)", tag, r.firstOff or -1))
    ok(r.maxTurn <= 120, string.format("%s: no hairpin, the sharpest early turn is %.0f deg", tag, r.maxTurn))
    ok(r.rearDots == 0, string.format("%s: no dot is drawn to the rear of the player (%d)", tag, r.rearDots))
    ok(r.dimMin >= 0.55, string.format("%s: no dim dot at the start (lowest fill %.2f)", tag, r.dimMin))
    ok(r.ringMin >= 0.45, string.format("%s: no dark ring on a faint dot (lowest ring %.2f)", tag, r.ringMin))
    return r
end

-- The two reported cases, at the reported coordinates.
checkCase("case A, east road, player 45,66 to pin 52,67", 45, 66, 52, 67)
checkCase("case B, Goldshire to Northshire, player 42,62 to pin 49,57", 42, 62, 49, 57)

-- Standing points around the two reports (one map unit apart), on and off the roads.
local function sweep(tag, x0, x1, y0, y1, gx, gy)
    local n, badTurn, badFirst, badRear, firstWorst, turnWorst, badKeys = 0, 0, 0, 0, 0, 0, {}
    for fx = x0, x1, 1 do
        for fy = y0, y1, 1 do
            local from, goal = pt(fx, fy), pt(gx, gy)
            G.world(from); G.world(goal)
            local straight = G.yards(from, goal)
            if straight and straight > 120 then
                local r = measure(fx, fy, gx, gy)
                n = n + 1
                turnWorst = math.max(turnWorst, r.maxTurn)
                firstWorst = math.max(firstWorst, r.firstOff or 0)
                if r.maxTurn > 120 then badTurn = badTurn + 1; badKeys[#badKeys + 1] = string.format("%d,%d %s turn %.0f", fx, fy, r.keys, r.maxTurn) end
                if r.rearDots > 0 then badRear = badRear + 1 end
            end
        end
    end
    io.write(string.format("%s: %d standing points, worst early turn %.0f deg, %d with a hairpin, %d with a dot to the rear\n", tag, n, turnWorst, badTurn, badRear))
    for k = 1, math.min(#badKeys, 5) do io.write("   ", badKeys[k], "\n") end
    ok(n >= 30, tag .. ": the sweep covers many standing points (" .. n .. ")")
    ok(badTurn == 0, tag .. ": no standing point starts with a hairpin (" .. badTurn .. ")")
    ok(badRear == 0, tag .. ": no standing point draws a dot to the rear (" .. badRear .. ")")
end
-- Along the east road, from Goldshire to the east, toward the pin at 52,67.
sweep("east road sweep", 43, 51, 63, 70, 52, 67)
-- Goldshire and the Northshire road, toward the pin at 49,57.
sweep("Northshire road sweep", 40, 46, 56, 66, 49, 57)

-- The planner on its own: the first road node is never to the rear of the walker.
do
    local from = pt(49, 65)
    local path = G.plan(from, pt(52, 67))
    ok(keyOf(path[1]) ~= "el_e1", "standing east of the road bend at 49,65 the route does not go back to the bend (" .. keysOf(path) .. ")")
    local r2 = measure(42, 65, 49, 57)
    ok(r2.maxTurn <= 120, string.format("standing on the Goldshire road point at 42,65 the first dots do not double back (%s, turn %.0f)", r2.keys, r2.maxTurn))
    local r3 = measure(49.5, 64.5, 52, 67)
    ok(r3.maxTurn <= 120 and r3.rearDots == 0, string.format("standing just past the road bend at 49.5,64.5 the first dots do not double back (%s, turn %.0f)", r3.keys, r3.maxTurn))
end

-- The fade: first dots are never faint, the ring follows the fill.
do
    ok(PK.FADE_FROM >= 0.55, "the fade starts at 55 percent fill or more (" .. PK.FADE_FROM .. ")")
    ok(math.abs(PK.ringAlpha(1) - 0.85) < 1e-9, "a full dot keeps its 85 percent ring")
    ok(PK.ringAlpha(0.6) < PK.ringAlpha(1), "a fading dot has a fainter ring")
end

-- The toc.
do
    local f = io.open(REPO .. "/Questmeister/Questmeister.toc")
    local toc = f:read("*a")
    f:close()
    ok(toc:match("## Interface: 16001") ~= nil, "toc Interface stays 16001")
    ok(toc:match("## Version: %d+%.%d+%.%d+%.%d+") ~= nil, "toc has a four-part Version")
end

io.write("RESULT passed=", passed, " failed=", failed, "\n")
if failed > 0 then
    os.exit(1)
end
io.write("OK route-start\n")
