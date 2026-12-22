-- Dungeon quests: quest 2040 (Underground Assault, item from Sneed's Shredder in the
-- Deadmines) is grouped under a "The Deadmines" node in Three Lanes, and with no
-- objective spot it routes to the Deadmines entrance from Outside's dungeon table.
-- Usage: lua5.1 tools/test_dungeon_quests.lua <repo>

local REPO = arg[1] or "."
local now = 1000
local frames = {}
local timers = {}
local tickers = {}
local chatLog = {}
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
        "Cancel", "SetFrameStrata", "EnableKeyboard", "SetOwner", "AddLine", "SetToplevel",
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
    for _, m in ipairs({ "SetToplevel", "SetScrollChild", "EnableMouseWheel", "SetJustifyV", "SetWordWrap",
        "StartMoving", "StopMovingOrSizing", "SetMaxLines", "SetVerticalScroll", "SetFont",
        "LockHighlight", "UnlockHighlight", "Enable", "Disable", "SetEnabled", "SetStatusBarTexture",
        "SetStatusBarColor", "SetOrientation", "SetSpacing", "SetClipsChildren", "SetMinMaxValues", "SetValue" }) do
        if o[m] == nil then
            o[m] = dummy
        end
    end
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

-- Track parents and fire OnShow / OnHide scripts, as the client does.
local baseCreate = CreateFrame
function CreateFrame(objType, name, parent, ...)
    local f = baseCreate(objType, name, parent, ...)
    f._parent = parent or UIParent
    f.SetParent = function(self, p) self._parent = p end
    f.GetParent = function(self) return self._parent end
    f._strata = nil
    f.SetFrameStrata = function(self, s) self._strata = s end
    f.GetFrameStrata = function(self) return self._strata end
    local show, hide = f.Show, f.Hide
    local function run(self, what)
        local fn = self._scripts[what]
        if fn then fn(self) end
        local hk = self._scripts["hook" .. what]
        if hk then hk(self) end
    end
    f.Show = function(self)
        local was = self._shown
        show(self)
        if not was then run(self, "OnShow") end
    end
    f.Hide = function(self)
        local was = self._shown
        hide(self)
        if was then run(self, "OnHide") end
    end
    f.IsVisible = function(self)
        local p = self
        while p and p ~= UIParent do
            if not p._shown then return false end
            p = p._parent
        end
        return self._shown and true or false
    end
    return f
end


-- Outside, read-only mock shaped like the real modules.
local dungeons = {
    [1581] = { "The Deadmines", { 10029 }, 40, { { 40, 42.5, 71.7 } } },
    [718] = { "Wailing Caverns", nil, 17, { { 17, 46, 36.5 } } },
    [1337] = { "Uldaman", { 1517 }, 3, { { 3, 44.6, 12.1 }, { 3, 65.2, 43.5 } } },
}
local ZoneDB = {
    GetDungeons = function(self) return dungeons end,
    GetUiMapIdByAreaId = function(self, a)
        return ({ [40] = 1436, [17] = 1413, [3] = 1417, [12] = 1429 })[a]
    end,
}
local quests = {
    [2040] = { objectives = { nil, nil, { { 7365, "Gnoam Sprecklesprocket" } } }, zoneOrSort = 1519 },
    [33] = { objectives = { { { 299, "Diseased Young Wolf" } } }, zoneOrSort = 12 },
}
local npcs = {
    [642] = { name = "Sneed's Shredder", spawns = { [1581] = { { -1, -1 } } } },
    [299] = { name = "Diseased Young Wolf", spawns = { [12] = { { 40, 50 } } } },
}
local items = { [7365] = { name = "Gnoam Sprecklesprocket", npcDrops = { 642 } } }
local OutsideDB = {
    QueryQuestSingle = function(id, key) local q = quests[id] return q and q[key] end,
    QueryNPCSingle = function(id, key) local q = npcs[id] return q and q[key] end,
    QueryObjectSingle = function() return nil end,
    QueryItemSingle = function(id, key) local q = items[id] return q and q[key] end,
}
OutsideLoader = {
    ImportModule = function(self, name)
        if name == "ZoneDB" then return ZoneDB end
        if name == "OutsideDB" then return OutsideDB end
        return nil
    end,
}

QUESTMEISTER_DB = nil
local qm = loadAddon(REPO .. "/Questmeister", tocFiles(REPO .. "/Questmeister/Questmeister.toc"), "Questmeister")
fire("ADDON_LOADED", "Questmeister")
fire("PLAYER_LOGIN")
local NAV = qm.NAV
local T = NAV.TL
zoneName, subName = "Ironforge", "Ironforge"
pos.map = 1455
C_Map.GetMapInfo = function(m) return { mapID = m, name = ({[1455]="Ironforge",[1431]="Duskwood",[1437]="Wetlands",[1417]="Arathi Highlands",[1432]="Loch Modan"})[m] or "Elwynn Forest", mapType = 3, parentMapID = 1415 } end
function UnitLevel() return 30 end
local log = {
  { isHeader = true, title = "Duskwood" },
  { questID = 174, title = "The Lost Ingots", level = 29 },
  { questID = 79, title = "The Legend of Stalvan", level = 35 },
  { isHeader = true, title = "Wetlands" },
  { questID = 279, title = "Claws from the Deep", level = 22 },
}
C_QuestLog.GetNumQuestLogEntries = function() return #log end
C_QuestLog.GetInfo = function(i) local e = log[i]; if not e then return nil end; local c = {}; for k,v in pairs(e) do c[k]=v end; c.isHeader = e.isHeader or false; return c end

-- Zone header open/close state: each zone header keeps its own state.
-- Usage: lua5.1 tools/test_zone_headers.lua <repo>
local passed, failed = 0, 0
local function ok(c, m) if c then passed = passed + 1 io.write("PASS ", m, "\n") else failed = failed + 1 io.write("FAIL ", m, "\n") end end
for i = 1, 200 do runDue() end
T.ensure(); T.frame:Show()
T.paint()

local function has(s, sub)
  s = tostring(s)
  for j = 1, #s - #sub + 1 do
    if s:sub(j, j + #sub - 1) == sub then return j end
  end
  return nil
end
local function headers(lane)
  local out = {}
  for _, r in ipairs(T.pools[lane] or {}) do
    if r._shown and r.tlHeader then out[#out + 1] = r end
  end
  return out
end
local function isShut(r) return has(tostring(r.title:GetText()), "PlusButton") ~= nil end
local function nameOf(r) return (tostring(r.title:GetText()):gsub("|T.-|t", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("^%s+", "")) end
local function clickHeader(lane, zone)
  for _, r in ipairs(headers(lane)) do
    if has(nameOf(r):lower(), zone:lower()) == 1 then r._scripts.OnClick(r, "LeftButton"); return true end
  end
  return false
end
local function state(lane)
  local s = {}
  for _, r in ipairs(headers(lane)) do s[#s + 1] = nameOf(r) .. (isShut(r) and "=+" or "=-") end
  return table.concat(s, " | ")
end
local function uniqueKeys(lane)
  local seen, n = {}, 0
  for _, r in ipairs(headers(lane)) do
    n = n + 1
    if seen[r.tlHeader] then return false, n end
    seen[r.tlHeader] = true
  end
  return true, n
end

-- Groups from the zone list carry usable keys.
qm.ZF.otherZonesOverride = 99
local prep = { pcall(qm.prepareQuestLogGroups) }
qm.ZF.otherZonesOverride = nil
local feedOnly, emptyKey = 0, 0
for _, g in ipairs(prep[2] or {}) do
  if g.feedOnly then feedOnly = feedOnly + 1 end
  if g.feedOnly and (g.key == nil or g.key == "") then emptyKey = emptyKey + 1 end
end
ok(feedOnly >= 3, "Zone Feed adds other zone groups (" .. feedOnly .. ")")
ok(emptyKey == 0, "Zone Feed groups carry their zone key (" .. emptyKey .. " empty)")

local d, n = uniqueKeys("pick")
ok(d and n >= 4, "Pick Up zone headers have separate keys (" .. n .. " headers): " .. state("pick"))
local before = state("pick")
ok(clickHeader("pick", "Duskwood"), "Pick Up has a Duskwood header")
local opened, wrong = 0, {}
for _, r in ipairs(headers("pick")) do
  local nm = nameOf(r)
  if has(nm:lower(), "duskwood") == 1 then
    if not isShut(r) then opened = opened + 1 end
  elseif not isShut(r) and not has(nm:lower(), "ironforge") and not tostring(r.tlHeader):find("^pick:dungeons") then
    wrong[#wrong + 1] = nm
  end
end
ok(opened == 1, "clicking Duskwood in Pick Up opens Duskwood")
ok(#wrong == 0, "clicking Duskwood in Pick Up leaves the other zones closed (" .. table.concat(wrong, ", ") .. ") before: " .. before .. " after: " .. state("pick"))

-- Close it again: only Duskwood closes.
clickHeader("pick", "Duskwood")
local duskShut = false
for _, r in ipairs(headers("pick")) do if has(nameOf(r):lower(), "duskwood") == 1 then duskShut = isShut(r) end end
ok(duskShut, "clicking Duskwood again closes Duskwood")

-- Open a second zone; it stays open on its own.
clickHeader("pick", "Wetlands")
local wet, others = false, 0
for _, r in ipairs(headers("pick")) do
  local nm = nameOf(r):lower()
  if has(nm, "wetlands") == 1 then wet = not isShut(r)
  elseif not has(nm, "ironforge") and not isShut(r) and not tostring(r.tlHeader):find("^pick:dungeons") then others = others + 1 end
end
ok(wet and others == 0, "opening Wetlands in Pick Up opens only Wetlands: " .. state("pick"))

-- Questing: keys uniqueKeys, and opening one other zone leaves the rest closed.
local dq, nq = uniqueKeys("quest")
ok(dq, "Questing zone headers have separate keys (" .. nq .. " headers)")
clickHeader("quest", "Wetlands")
local qwet, qbad = false, 0
for _, r in ipairs(headers("quest")) do
  local nm = nameOf(r):lower()
  if has(nm, "wetlands") == 1 then qwet = not isShut(r)
  elseif not has(nm, "duskwood") and not isShut(r) and not tostring(r.tlHeader):find("^quest:dungeons") then qbad = qbad + 1 end
end
ok(qwet and qbad == 0, "opening Wetlands in Questing opens only Wetlands: " .. state("quest"))

-- Turn In keys: uniqueKeys whenever there are headers.
local dt = uniqueKeys("turn")
ok(dt, "Turn In zone headers have separate keys: " .. state("turn"))

-- The helper treats an empty key as missing and uses the zone name.
ok(T.zoneHeadKey and T.zoneHeadKey("zone:", "", "Loch Modan") == "zone:loch modan", "empty key falls back to the zone name")
ok(T.zoneHeadKey and T.zoneHeadKey("zone:", nil, "Loch Modan") == "zone:loch modan", "missing key falls back to the zone name")
ok(not T.zoneHeadKey or T.zoneHeadKey("zone:", "duskwood", "Duskwood") == "zone:duskwood", "a real key is kept")

io.write(string.format("%d passed, %d failed\n", passed, failed))
if failed > 0 then os.exit(1) end
