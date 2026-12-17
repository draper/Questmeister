-- Stubbed Lua 5.1 test for Questmeister 0.2.7.2: road recording picks up again after login
-- (same session, samples kept, the first new sample is an absolute row) and stays off when off;
-- NPC spots are saved from quest, gossip, vendor, trainer, bank and flight master dialogs.
-- Usage: lua5.1 tools/test_rec_resume_npc.lua <repo>   (repo holds Questmeister/)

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
local function copy(t)
    if type(t) ~= "table" then return t end
    local o = {}
    for k, v in pairs(t) do o[k] = copy(v) end
    return o
end
-- Tickers keep their interval here so the 1 s recording ticker can be told from the others.
C_Timer.NewTicker = function(sec, fn)
    local tk = { fn = fn, cancelled = false, sec = sec }
    tickers[#tickers + 1] = tk
    return { Cancel = function() tk.cancelled = true end }
end
print = function(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
    chatLog[#chatLog + 1] = table.concat(parts, " ")
end
local function activeTickers()
    local n = 0
    for _, tk in ipairs(tickers) do if not tk.cancelled and tk.sec == 1 then n = n + 1 end end
    return n
end
local function registered(event)
    for _, f in ipairs(frames) do
        if f._events[event] then return true end
    end
    return false
end
-- A login: fresh frames, timers and addon chunk, the saved table carried over (as the client does).
local qm
local function login(saved)
    frames, timers, tickers = {}, {}, {}
    QUESTMEISTER_DB = copy(saved)
    qm = loadAddon(REPO .. "/Questmeister", tocFiles(REPO .. "/Questmeister/Questmeister.toc"), "Questmeister")
    fire("ADDON_LOADED", "Questmeister")
    fire("PLAYER_LOGIN")
    fire("PLAYER_ENTERING_WORLD")
    return qm.NAV.G
end
local function walk(dx, dy)
    pos.mx, pos.my = pos.mx + dx, pos.my + dy
end

-- ---------------------------------------------------------------- 1. first login, recording turned on
local G = login(nil)
ok(activeTickers() == 0, "a fresh login with no recording starts no ticker")
ok(not registered("PLAYER_STARTED_MOVING"), "a fresh login with no recording does not listen for movement")
G.RecordCommand("on")
local r = G.rec()
ok(r.on == true and r.session == 1, "roadrec on starts session 1")
ok(activeTickers() == 1, "roadrec on starts the 1 s ticker")
for _ = 1, 3 do walk(0.002, 0.001); advance(1) end
fire("PLAYER_STARTED_MOVING"); walk(0.003, 0); advance(1)
fire("PLAYER_STOPPED_MOVING")
local packed1, nPack1, pts1 = r.packed, r.nPack, #r.pts
local dec1 = G.packDecode(r)
ok(dec1 and #dec1.samples == nPack1 and nPack1 >= 5, "session 1 samples decode (" .. tostring(nPack1) .. ")")
local lastX1 = dec1.samples[#dec1.samples].x

-- ---------------------------------------------------------------- 2. /reload with recording on
local saved = copy(QUESTMEISTER_DB)
now = now + 30
G = login(saved)
r = G.rec()
ok(r.on == true, "recording is still on after /reload")
ok(r.session == 1, "the session is not counted up by the login")
ok(r.packed == packed1, "the packed samples are untouched by the login itself")
ok(#r.pts == pts1, "the saved road points are untouched by the login")
ok(activeTickers() == 1, "the login starts exactly one recording ticker")
ok(registered("PLAYER_STARTED_MOVING") and registered("PLAYER_STOPPED_MOVING") and registered("ZONE_CHANGED")
    and registered("ZONE_CHANGED_NEW_AREA"), "the login registers the movement and zone events")
ok(G.recResumed == true, "the resume flag is set")
local resumedMsg = false
for _, m in ipairs(chatLog) do if tostring(m):match("picked up again after login") then resumedMsg = true end end
ok(resumedMsg, "one chat line says the recording was picked up again")
fire("PLAYER_LOGIN")
ok(activeTickers() == 1, "a second PLAYER_LOGIN does not stack a second ticker")
local expect = {}
for _ = 1, 4 do
    walk(-0.004, 0.002)
    advance(1)
    expect[#expect + 1] = { math.floor(pos.mx * 1000 + 0.5) / 10, math.floor(pos.my * 1000 + 0.5) / 10 }
end
fire("PLAYER_STARTED_MOVING")
ok(r.nPack == nPack1 + 5, "samples are appended after the login (" .. tostring(r.nPack) .. " = " .. nPack1 .. " + 5)")
ok(string.sub(r.packed, 1, #packed1) == packed1, "the old packed string is kept as the start of the new one")
local tail = string.sub(r.packed, #packed1 + 1)
ok(string.sub(tail, 1, 3) == ";A,", "the first sample after the login is an absolute row")
ok(not tail:match(";S,"), "no session marker is added by the login")
local dec2 = G.packDecode(r)
ok(dec2 and #dec2.samples == r.nPack, "the whole pack decodes, old and new samples (" .. tostring(dec2 and #dec2.samples) .. ")")
local good = true
for i = 1, 4 do
    local s = dec2.samples[nPack1 + i]
    if not (s and math.abs(s.x - expect[i][1]) < 0.001 and math.abs(s.y - expect[i][2]) < 0.001 and s.map == 1429 and s.s == 1) then
        good = false
        io.write(string.format("  sample %d: got %s,%s want %s,%s\n", i, tostring(s and s.x), tostring(s and s.y), expect[i][1], expect[i][2]))
    end
end
ok(good, "the samples after the login decode to the exact positions walked")
ok(dec2.samples[nPack1].x == lastX1, "the last sample before the login is unchanged")
ok(dec2.samples[nPack1 + 5].k == "start", "a start event after the login is recorded")
-- the Python decoder rule (A row absolute) is the same one packDecode uses; checked above.

-- ---------------------------------------------------------------- 3. /reload with recording off
G.RecordCommand("off")
ok(activeTickers() == 0, "roadrec off stops the ticker")
saved = copy(QUESTMEISTER_DB)
local packedOff, nOff = r.packed, r.nPack
G = login(saved)
r = G.rec()
ok(r.on == false, "recording stays off after /reload")
ok(activeTickers() == 0, "no recording ticker starts when recording is off")
ok(not registered("PLAYER_STARTED_MOVING"), "no movement events are registered when recording is off")
ok(G.recResumed ~= true, "the resume flag stays clear when recording is off")
advance(1, 5)
fire("PLAYER_STARTED_MOVING")
ok(r.packed == packedOff and r.nPack == nOff, "nothing is appended while recording is off")

-- ---------------------------------------------------------------- 4. NPC spots
local guids, names = {}, {}
UnitGUID = function(unit) return guids[unit] end
UnitName = function(unit) return names[unit] end
local function talk(event, guid, name, unit)
    guids, names = {}, {}
    unit = unit or "npc"
    guids[unit], names[unit] = guid, name
    fire(event)
end
pos.mx, pos.my = 0.4210, 0.6577
zoneName, subName = "Elwynn Forest", "Goldshire"
now = 5000
local cases = {
    { "QUEST_DETAIL", 197, "Marshal McBride", "quest giver" },
    { "QUEST_GREETING", 240, "Marshal Dughan", "quest giver" },
    { "QUEST_PROGRESS", 241, "Remy", "quest giver" },
    { "QUEST_COMPLETE", 261, "Bridge guard", "quest giver" },
    { "GOSSIP_SHOW", 6774, "Falkhaan Isenstrider", "gossip" },
    { "MERCHANT_SHOW", 1213, "Godric Rothgar", "vendor" },
    { "TRAINER_SHOW", 911, "Llane Beshere", "trainer" },
    { "BANKFRAME_OPENED", 2455, "Olivia Burnside", "bank" },
    { "TAXIMAP_OPENED", 352, "Dungar Longdrink", "flight master" },
}
for i, c in ipairs(cases) do
    now = now + 100
    talk(c[1], string.format("Creature-0-4372-0-12-%d-0000ABCDEF", c[2]), c[3])
end
local spots = QUESTMEISTER_DB.npcSpots
ok(type(spots) == "table", "QUESTMEISTER_DB.npcSpots exists")
for i, c in ipairs(cases) do
    local s = spots and spots[c[2]]
    ok(s and s.name == c[3] and s.role == c[4] and s.map == 1429 and s.x == 42.1 and s.y == 65.8
        and s.zone == "Elwynn Forest" and s.sub == "Goldshire" and s.time == 5000 + i * 100 and s.n == 1,
        c[1] .. " saves " .. c[3] .. " (" .. c[2] .. ") as " .. c[4] .. " with map, x, y, zone and time")
end
-- gossip first, then the vendor dialog of the same NPC: role stays vendor
now = spots[1213].time + 10
talk("GOSSIP_SHOW", "Creature-0-4372-0-12-1213-0000ABCDEF", "Godric Rothgar")
talk("MERCHANT_SHOW", "Creature-0-4372-0-12-1213-0000ABCDEF", "Godric Rothgar")
talk("GOSSIP_SHOW", "Creature-0-4372-0-12-1213-0000ABCDEF", "Godric Rothgar")
ok(spots[1213].role == "vendor" and spots[1213].roles.gossip and spots[1213].roles.vendor, "gossip does not replace the vendor role")
ok(spots[1213].n == 1, "dialogs within 60 s count as one visit")
now = now + 3600
pos.mx, pos.my = 0.30, 0.40
talk("MERCHANT_SHOW", "Creature-0-4372-0-12-1213-0000ABCDEF", "Godric Rothgar")
ok(spots[1213].n == 2 and spots[1213].x == 30.0 and spots[1213].y == 40.0, "a later visit counts up and keeps the latest spot")
-- no NPC unit, an object, a player: skipped
local count = 0
for _ in pairs(spots) do count = count + 1 end
talk("BANKFRAME_OPENED", nil, nil)
talk("BANKFRAME_OPENED", "GameObject-0-4372-0-12-1234-0000ABCDEF", "Bank")
talk("GOSSIP_SHOW", "Player-4372-0ABCDEF1", "Someone")
local count2 = 0
for _ in pairs(spots) do count2 = count2 + 1 end
ok(count2 == count, "dialogs with no NPC unit, an object or a player are skipped")
-- fall back to the target when npc is not set
talk("MERCHANT_SHOW", "Creature-0-4372-0-12-54-0000ABCDEF", "Corina Steele", "target")
ok(spots[54] and spots[54].name == "Corina Steele" and spots[54].role == "vendor", "falls back to the target when the npc unit is empty")
-- no name from the unit: Questie name through the adapter (stubbed)
local A = qm.QuestieFeedAdapter
local oldField = A.NpcField
A.NpcField = function(id, key) if id == 66 and key == "name" then return "Tharynn Bouden" end end
talk("MERCHANT_SHOW", "Creature-0-4372-0-12-66-0000ABCDEF", nil)
A.NpcField = oldField
ok(spots[66] and spots[66].name == "Tharynn Bouden", "a missing unit name is filled from Questie's NPC data")
-- bounded
G.NPC_MAX = 5
for i = 1, 4 do
    now = now + 100
    talk("GOSSIP_SHOW", string.format("Creature-0-4372-0-12-%d-0000ABCDEF", 9000 + i), "Extra " .. i)
end
local n3 = 0
for _ in pairs(spots) do n3 = n3 + 1 end
ok(n3 == 5 and spots[9004] and spots[9001] and not spots[197], "the list is cut to NPC_MAX, oldest first (" .. n3 .. ")")
-- the slash listing runs
chatLog = {}
G.NpcCommand("3")
ok(#chatLog >= 1, "/questmeister npcs prints the list (" .. #chatLog .. " lines)")
for _, m in ipairs(chatLog) do io.write("  ", tostring(m), "\n") end
-- the recording pack format did not change
ok(string.sub(QUESTMEISTER_DB.roadRecord.packed, 1, 4) == "QM1|", "the packed samples still start with QM1|")

io.write("RESULT passed=", passed, " failed=", failed, "\n")
if failed == 0 then io.write("OK rec-resume-npc\n") end
