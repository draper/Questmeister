-- Stubbed Lua 5.1 checks for Questmeister 0.2.7.7: /questmeister scale (parsing, clamping,
-- saving, applying, frames made later, dragged frames keep their spot, desktop default).
-- Usage: lua5.1 tools/test_scale.lua <repo>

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

local chat = {}
function print(...)
    local parts = {}
    for i = 1, select("#", ...) do
        parts[i] = tostring((select(i, ...)))
    end
    chat[#chat + 1] = table.concat(parts, "\t")
end

local function dummy()
    return nil
end

local function newObj(objType, parent)
    local o = {
        _scripts = {}, _events = {}, _shown = false, _w = 100, _h = 100, _parent = parent,
        _points = {}, _text = "", _type = objType or "Frame", _kids = {}, _scale = 1,
        _clamped = false, _left = 300, _top = 700,
    }
    local names = {
        "SetParent", "SetPoint", "ClearAllPoints", "SetFrameStrata", "SetFrameLevel", "SetSize",
        "SetWidth", "SetHeight", "SetText", "GetText", "SetJustifyH", "SetJustifyV", "SetFontObject",
        "SetTextColor", "RegisterEvent", "UnregisterEvent", "Show", "Hide", "IsShown", "GetChecked",
        "SetChecked", "GetParent", "GetName",
    }
    for _, m in ipairs(names) do
        o[m] = dummy
    end
    o.SetScript = function(self, what, fn) self._scripts[what] = fn end
    o.GetScript = function(self, what) return self._scripts[what] end
    o.RegisterEvent = function(self, e) self._events[e] = true end
    o.CreateFontString = function(self) return newObj("FontString", self) end
    o.CreateTexture = function(self) return newObj("Texture", self) end
    o.SetText = function(self, s) self._text = s end
    o.SetScale = function(self, s) self._scale = s end
    o.GetScale = function(self) return self._scale end
    o.GetEffectiveScale = function(self) return self._scale end
    o.SetClampedToScreen = function(self, v) self._clamped = v and true or false end
    o.GetLeft = function(self) return self._left end
    o.GetTop = function(self) return self._top end
    o.ClearAllPoints = function(self) self._points = {} end
    o.SetPoint = function(self, ...) self._points[#self._points + 1] = { ... } end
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

C_Timer = { After = function(_, fn) fn() end }
C_AddOns = { GetAddOnMetadata = function() return "0.2.7.7" end, IsAddOnLoaded = function() return true end }
SlashCmdList = {}
strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
UIParent = newObj("Frame")
QUESTMEISTER_DB = nil

local function load(path, QM)
    local chunk, err = loadfile(REPO .. "/Questmeister/" .. path)
    if not chunk then
        error(path .. ": " .. tostring(err))
    end
    chunk("Questmeister", QM)
end

local QM = {}
load("Core.lua", QM)
load("Slash.lua", QM)

local function slash(msg)
    chat = {}
    SlashCmdList.QUESTMEISTER(msg)
    return table.concat(chat, "\n")
end

-- Parsing
ok(QM.parseScale("0.75") == 0.75, "0.75 is a scale")
ok(QM.parseScale("1") == 1, "1 is a scale")
ok(QM.parseScale("75") == 0.75, "75 is a percent")
ok(QM.parseScale("75%") == 0.75, "75% is a percent")
ok(QM.parseScale(" 50 ") == 0.5, "50 percent is the low end")
ok(QM.parseScale("150") == 1.5, "150 percent is the high end")
ok(QM.parseScale("0.5") == 0.5 and QM.parseScale("1.5") == 1.5, "0.5 and 1.5 are accepted")
ok(QM.parseScale("0.666") == 0.67, "scale is rounded to two places")
ok(QM.parseScale("abc") == nil, "text is refused")
ok(QM.parseScale("") == nil, "empty is refused")
ok(QM.parseScale("0") == nil and QM.parseScale("-1") == nil, "zero and negatives are refused")
local v, clamped = QM.parseScale("0.2")
ok(v == 0.5 and clamped == true, "0.2 is held to 0.5")
v, clamped = QM.parseScale("2")
ok(v == 1.5 and clamped == true, "2 is held to 1.5")
v, clamped = QM.parseScale("300")
ok(v == 1.5 and clamped == true, "300 percent is held to 1.5")
v, clamped = QM.parseScale("10")
ok(v == 0.5 and clamped == true, "10 percent is held to 0.5")
v, clamped = QM.parseScale("0.8")
ok(clamped == false, "an in-range value is not flagged")

-- Defaults and usage
ok(QM.getScale() == 1, "default scale is 1.0")
ok(QUESTMEISTER_DB.settings.uiScale == 1, "default is in the settings table")
local text = slash("scale")
ok(text:match("panel scale is 1") ~= nil and text:match("scale reset") ~= nil, "/questmeister scale prints the value and usage")
ok(slash("") :match("scale %[0%.5%-1%.5|reset%]") ~= nil, "the usage line lists scale")

-- Frames that exist apply at once; a frame made later picks the scale up
local lode = CreateFrame("Frame", "QuestmeisterLodestar", UIParent)
local lanes = CreateFrame("Frame", "QuestmeisterLanesFrame", UIParent)
local minimapDot = CreateFrame("Frame", "QuestmeisterMinimapRoute", UIParent)
text = slash("scale 0.75")
ok(QUESTMEISTER_DB.settings.uiScale == 0.75, "scale 0.75 is saved")
ok(lode:GetScale() == 0.75 and lanes:GetScale() == 0.75, "existing panels are scaled at once")
ok(minimapDot:GetScale() == 1, "the minimap route frame is not touched")
ok(lode._clamped == true, "a scaled panel is kept on screen")
ok(text:match("0%.75") ~= nil and text:match("saved") ~= nil, "the reply names the value and says it is saved")
local late = CreateFrame("Frame", "QuestmeisterNavBar", UIParent)
QM.scaleFrame(late)
ok(late:GetScale() == 0.75, "a frame made later gets the saved scale")
local lateLog = CreateFrame("Frame", "QuestmeisterQuestLogFrame", UIParent)
ok(lateLog:GetScale() == 1, "a frame is not scaled until its code asks")
QM.applyScale()
ok(lateLog:GetScale() == 0.75, "applyScale (login and reload) reaches every listed panel")

-- Percent and clamped input through the slash
text = slash("scale 60")
ok(QUESTMEISTER_DB.settings.uiScale == 0.6 and lode:GetScale() == 0.6, "scale 60 sets 0.6")
text = slash("scale 2")
ok(QUESTMEISTER_DB.settings.uiScale == 1.5 and text:match("held") ~= nil, "scale 2 is held to 1.5 and says so")
text = slash("scale banana")
ok(QUESTMEISTER_DB.settings.uiScale == 1.5 and text:match("needs a number") ~= nil, "bad text leaves the saved value alone")

-- A dragged panel keeps its place on the screen
local dragged = lode
dragged._stayPut = true
dragged._left, dragged._top = 400, 600
dragged._scale = 1.0
QUESTMEISTER_DB.settings.uiScale = 1.0
slash("scale 0.5")
local p = dragged._points[#dragged._points]
ok(p and p[1] == "TOPLEFT" and p[3] == "BOTTOMLEFT", "a dragged panel is re-anchored to the screen corner")
ok(p and math.abs(p[4] - 800) < 0.001 and math.abs(p[5] - 1200) < 0.001, "its offsets keep the same spot at the new scale")
local fresh = lanes
local before = #fresh._points
slash("scale 0.8")
ok(#fresh._points == before, "a panel that was not dragged keeps its own anchor")

-- Reset
text = slash("scale reset")
ok(QUESTMEISTER_DB.settings.uiScale == 1 and lode:GetScale() == 1 and lanes:GetScale() == 1, "reset puts every panel back to 1.0")
ok(QM.getScale() == 1, "getScale reads 1.0 after reset")
QUESTMEISTER_DB.settings.uiScale = "junk"
ok(QM.getScale() == 1, "a damaged saved value reads as 1.0")
QUESTMEISTER_DB.settings.uiScale = 7
ok(QM.getScale() == 1, "an out-of-range saved value reads as 1.0")

-- At 1.0 a new frame is not forced on screen (desktop behavior unchanged)
QUESTMEISTER_DB.settings.uiScale = 1
local plain = CreateFrame("Frame", "QuestmeisterTripFrame", UIParent)
QM.scaleFrame(plain)
ok(plain:GetScale() == 1 and plain._clamped == false, "at 1.0 a new frame is left as it was")

-- Source checks: every panel's creation code asks for the scale
local function readAll(path)
    local fh = io.open(REPO .. "/Questmeister/" .. path, "r")
    local s = fh and fh:read("*a") or ""
    if fh then fh:close() end
    return s
end
for _, spec in ipairs({
    { "Lodestar.lua", "QuestmeisterLodestar\"" }, { "Lanes.lua", "QuestmeisterLanesFrame\"" },
    { "Lanes.lua", "QuestmeisterQuestTextFrame\"" }, { "Panel.lua", "QuestmeisterQuestLogFrame\"" },
    { "PickList.lua", "QuestmeisterQuestPickFrame\"" }, { "NavBar.lua", "QuestmeisterNavBar\"" },
    { "Navigation.lua", "QuestmeisterTripFrame\"" }, { "Guide.lua", "QuestmeisterNavArrow\"" },
    { "About.lua", "QuestmeisterAboutFrame\"" },
}) do
    local src = readAll(spec[1])
    local after = src:match(spec[2] .. "[^\n]*\n(.-\n.-\n.-\n)") or ""
    ok(after:match("QM%.scaleFrame") ~= nil, spec[2]:gsub('"', "") .. " asks for the saved scale when created")
end
local toc = readAll("Questmeister.toc")
ok(toc:match("## Version: 0%.2%.7%.7") ~= nil and toc:match("Interface: 16001") ~= nil, "toc is 0.2.7.7 on interface 16001")

io.write(string.format("RESULT %d passed, %d failed\n", passed, failed))
if failed > 0 then
    os.exit(1)
end
