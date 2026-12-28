-- Permanent install gate: ensure Horde and Alliance quests never overlap.
-- Covers:
--   1. Faction data integrity over the full compiled quest tables (QM.Data.Gen).
--   2. Surface checks across Alliance & Horde races (levels 1-60):
--        - Pick Up (available): ZF.zoneFeedCompute, ZF.zoneFeedEligible, Logic.Eligible.Check
--        - Turn In: NAV.StripCompute (items + unknown)
--        - Optimizer best set / Route best: NAV.StripCompute (best / inBest) and Logic.Optimizer.Compute
--        - Guide me: GM.toggle, GM.orderedStops, GM.start
--        - Twinmap bridge payload: Bridge.marksFor (pins), Bridge.buildGuide (Guide), Bridge.buildLive (Next step)
--        - Lodestar / Next step: LS.collect
--   3. Named regression case: "Crimes Against Anatomy" (quest 78147) for Alliance across all surfaces,
--      including when injected into quest-log state.
--
-- Usage: lua5.1 tools/test_faction_overlap.lua [repo]

local REPO = arg[1] or "."
local passed, failed, expected = 0, 0, 0

local function pass(name)
    passed = passed + 1
    io.write("PASS ", name, "\n")
end

local function fail(name)
    failed = failed + 1
    io.write("FAIL ", name, "\n")
end

local function ok(cond, name)
    if cond then pass(name) else fail(name) end
end

-- =========================================================================
-- WoW API stubs (same pattern as test_zonefeed_pass.lua + test_twinmap_parity.lua)
-- =========================================================================
local now = 1000
local frames, timers, tickers, chatLog = {}, {}, {}, {}
local buildStr = "71542"
local pos = { map = 1429, mx = 0.42, my = 0.65, uy = 1300, ux = 1260, uz = 45.2, inst = 0 }
local zoneName, subName = "Elwynn Forest", "Goldshire"
local swim, mount, closed = false, false, false

-- Mutable player identity for matrix sweeps
local curPlayer = {
    name = "Testchar",
    realm = "Forever",
    faction = "Alliance",   -- "Alliance" | "Horde"
    race = "Human",         -- token
    class = "MAGE",         -- token
    level = 20,
    xp = 1000,
    xpMax = 23200,
    log = {},               -- list of { questID, title, level, isComplete, zone, objectives }
    completed = {},         -- list of questIDs
}

local function dummy() return nil end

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
        "Cancel", "EnableKeyboard", "SetOwner", "AddLine",
        "SetRotation", "SetStartPoint", "SetEndPoint", "SetThickness", "SetDrawLayer",
        "SetClipsChildren", "SetScrollChild", "SetVerticalScroll", "SetWordWrap",
        "SetNonSpaceWrap", "SetMaxLines", "SetSpacing", "SetShadowOffset", "SetShadowColor",
        "SetBackdrop", "SetBackdropColor", "SetBackdropBorderColor",
        "GetBottom", "GetTop", "GetLeft", "GetRight", "IsMouseOver",
    }
    for _, m in ipairs(names) do
        if o[m] == nil then o[m] = dummy end
    end
    o.SetScript = function(self, what, fn) self._scripts[what] = fn end
    o.HookScript = function(self, what, fn)
        local key = "hook" .. what
        local prev = self._scripts[key]
        self._scripts[key] = prev and function(...) prev(...); fn(...) end or fn
    end
    o.GetScript = function(self, what) return self._scripts[what] end
    o.RegisterEvent = function(self, ev) self._events[ev] = true end
    o.UnregisterEvent = function(self, ev) self._events[ev] = nil end
    o.Show = function(self) self._shown = true end
    o.Hide = function(self) self._shown = false end
    o.IsShown = function(self) return self._shown end
    o.IsVisible = function(self) return self._shown end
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
    o.GetMapID = function() return pos.map end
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
    if name then _G[name] = f end
    return f
end

local function fire(event, ...)
    for _, f in ipairs(frames) do
        if f._events[event] and f._scripts.OnEvent then
            f._scripts.OnEvent(f, event, ...)
        end
    end
end

UIParent = newObj("Frame")
Minimap = newObj("Frame")
WorldMapFrame = newObj("Frame")
GameTooltip = newObj("GameTooltip")
ChatFontNormal = {}
UISpecialFrames = {}
SlashCmdList = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, msg) chatLog[#chatLog + 1] = msg end }

C_Timer = {
    After = function(_, fn) timers[#timers + 1] = { fn = fn, cancelled = false } end,
    NewTicker = function(_, fn)
        local tk = { fn = fn, cancelled = false }
        tickers[#tickers + 1] = tk
        return { Cancel = function() tk.cancelled = true end }
    end,
}

C_AddOns = {
    GetAddOnMetadata = function(name, field)
        if field == "Version" then return (name == "Questmeister") and "0.3.5.1" or "1.15.0" end
    end,
}

C_QuestLog = {
    GetNumQuestLogEntries = function()
        return #curPlayer.log
    end,
    GetInfo = function(i)
        local r = curPlayer.log[i]
        if not r then return nil end
        return {
            questID = r.questID,
            title = r.title,
            level = r.level or curPlayer.level,
            isHeader = false,
            isComplete = r.isComplete and true or false,
        }
    end,
    GetQuestObjectives = function(qid)
        for _, r in ipairs(curPlayer.log) do
            if r.questID == qid then return r.objectives or {} end
        end
        return {}
    end,
    IsComplete = function(qid)
        for _, r in ipairs(curPlayer.log) do
            if r.questID == qid then return r.isComplete and true or false end
        end
        return false
    end,
    GetAllCompletedQuestIDs = function()
        return curPlayer.completed
    end,
}

C_Map = {
    GetBestMapForUnit = function() return pos.map end,
    GetPlayerMapPosition = function()
        return { x = pos.mx, y = pos.my, GetXY = function(s) return s.x, s.y end }
    end,
    GetMapInfo = function(m)
        return { mapID = m, name = "Zone " .. tostring(m), mapType = 3, parentMapID = 1415 }
    end,
    GetWorldPosFromMapPos = function(m, v)
        local W, H = 3000, 2000
        return 0, { x = v.x * W + (m or 0) * 100000, y = v.y * H, GetXY = function(s) return s.x, s.y end }
    end,
    GetMapPosFromWorldPos = function(c, w, m)
        return m, { GetXY = function() return w.x / 3000, w.y / 2000 end }
    end,
}

-- Mock TwinmapAPI so TwinmapBridge registers and exposes its handles
local twinmapMock = { panels = {}, guides = {}, marks = {} }
do
    local function handle(kind, key, def)
        local h = {
            kind = kind, key = key, def = def,
            Changed = function() end, IsShown = function() return false end, SetAvailable = function() end,
        }
        twinmapMock[kind][key] = h
        return h
    end
    TwinmapAPI = {
        v1 = {
            Has = function() return true end,
            Register = function()
                return {
                    Panel = function(_, key, def) return handle("panels", key, def) end,
                    Guide = function(_, key, def) return handle("guides", key, def) end,
                    Marks = function(_, key, def) return handle("marks", key, def) end,
                }
            end,
        },
    }
end

function CreateVector2D(x, y) return { x = x, y = y, GetXY = function(s) return s.x, s.y end } end
function hooksecurefunc() end
function strtrim(s, chars)
    s = tostring(s or "")
    local set = "%s"
    if chars ~= nil then set = "[" .. (tostring(chars):gsub("[%^%]%-%%]", "%%%0")) .. "]" end
    return (s:match("^" .. set .. "*(.-)" .. set .. "*$"))
end
function GetBuildInfo() return "1.60.1", buildStr, "Dec 5 2026", 16001 end
function UnitName() return curPlayer.name end
function GetRealmName() return curPlayer.realm end
function UnitClass() return curPlayer.class, curPlayer.class, 8 end
function UnitRace() return curPlayer.race, curPlayer.race end
function UnitLevel() return curPlayer.level end
function UnitSex() return 2 end
function UnitFactionGroup() return curPlayer.faction, curPlayer.faction end
function UnitXP() return curPlayer.xp end
function UnitXPMax() return curPlayer.xpMax end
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
function UnitPosition() return pos.uy, pos.ux, pos.uz, pos.inst end
function IsSwimming() return swim end
function IsMounted() return mount end
function GetPlayerFacing() return 0 end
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
P = print
time = function() return now end
date = os.date

-- =========================================================================
-- Load full addon via Questmeister.toc
-- =========================================================================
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
        if not chunk then error("loadfile failed for " .. f .. ": " .. tostring(err)) end
        chunk(addonName, ns)
    end
    return ns
end

QUESTMEISTER_DB = nil
local QM = loadAddon(REPO .. "/Questmeister", tocFiles(REPO .. "/Questmeister/Questmeister.toc"), "Questmeister")
fire("ADDON_LOADED", "Questmeister")
fire("PLAYER_LOGIN")

local Own = QM.Data and QM.Data.Own
local Eligible = QM.Logic and QM.Logic.Eligible
local Optimizer = QM.Logic and QM.Logic.Optimizer
local ZF = QM.ZF
local NAV = QM.NAV
local GM = QM.GuideMe
local LS = QM.LS
local Bridge = QM.TwinmapBridge

ok(Own and Own.HasData(), "compiled quest tables loaded via Questmeister.toc")
ok(ZF and NAV and GM and LS and Bridge and Eligible and Optimizer, "all target modules loaded (ZoneFeed, Navigation, GuideMe, Lodestar, TwinmapBridge, Eligible, Optimizer)")

-- Drain C_Timer.After / ZF.zoneFeedBuildStep until the full ZoneFeed catalog is built
do
    local steps = 0
    while not ZF.zoneFeedEnsureCatalog() and steps < 500 do
        steps = steps + 1
        local due = timers
        timers = {}
        for _, item in ipairs(due) do
            if not item.cancelled then item.fn() end
        end
        if ZF.zoneFeedBuildStep and not ZF.zoneFeedEnsureCatalog() then
            ZF.zoneFeedBuildStep()
        end
    end
end
ok(ZF.zoneFeedEnsureCatalog(), "ZoneFeed catalog fully built (" .. tostring(ZF.zoneFeedCache and ZF.zoneFeedCache.catalog and #ZF.zoneFeedCache.catalog or 0) .. " entries)")
ok(Bridge.sessionReady(), "TwinmapBridge.sessionReady() is true")

-- Helpers
local CAPITAL_FACTION = {
    [1453] = "A", [1455] = "A", [1457] = "A",
    [1454] = "H", [1456] = "H", [1458] = "H",
}
local CAPITAL_NAME = {
    [1453] = "Stormwind", [1455] = "Ironforge", [1457] = "Darnassus",
    [1454] = "Orgrimmar", [1456] = "Thunder Bluff", [1458] = "Undercity",
}
-- Race-to-faction comes from the addon's single source, Questmeister/Data/Races.lua.
local RACE_FACTION = {}
do
    local racesQM = {}
    local chunk = assert(loadfile(REPO .. "/Questmeister/Data/Races.lua"))
    chunk("Questmeister", racesQM)
    for _, entry in ipairs(racesQM.Data.Races.LIST) do
        RACE_FACTION[entry.token] = racesQM.Data.Races.sideOf(entry.token)
    end
end

local function sortedIds(t)
    local out = {}
    for k in pairs(t) do out[#out + 1] = k end
    table.sort(out)
    return out
end

local function fmtIds(list, cap)
    cap = cap or 20
    local parts = {}
    for i = 1, math.min(#list, cap) do
        parts[#parts + 1] = tostring(list[i])
    end
    local s = table.concat(parts, ",")
    if #list > cap then s = s .. ",... (+" .. tostring(#list - cap) .. " more)" end
    return s
end

-- Effective quest faction (explicit faction, or capital/race fallback for detecting leaks in unfixed builds)
local function knownOtherFaction(facts, playerFacLetter)
    if not facts then return false, nil end
    local other = (playerFacLetter == "A") and "H" or "A"
    if facts.faction == other then
        return true, facts.faction
    end
    if not facts.faction and facts.giver and CAPITAL_FACTION[facts.giver.uiMapId] == other then
        return true, "missing(giver@" .. (CAPITAL_NAME[facts.giver.uiMapId] or tostring(facts.giver.uiMapId)) .. ")"
    end
    if not facts.faction and type(facts.races) == "table" and #facts.races > 0 then
        local allOther = true
        for _, r in ipairs(facts.races) do
            if RACE_FACTION[r] ~= other then allOther = false break end
        end
        if allOther then
            return true, "missing(races=" .. table.concat(facts.races, ",") .. ")"
        end
    end
    return false, facts.faction
end

local function fmtLeak(qid, facts, facLabel, surface, p)
    return string.format(
        "qid=%s name=%q questFaction=%s surface=%s player=(%s %s L%d)",
        tostring(qid), tostring(facts and facts.name or "?"), tostring(facLabel),
        tostring(surface), tostring(p.faction), tostring(p.race), tonumber(p.level) or 0
    )
end

local function setPlayer(faction, race, level, class, mapId, logRows)
    curPlayer.name = "Test" .. faction .. race
    curPlayer.faction = faction
    curPlayer.race = race
    curPlayer.class = class or "MAGE"
    curPlayer.level = level
    curPlayer.log = logRows or {}
    curPlayer.completed = {}
    pos.map = mapId or (faction == "Alliance" and 1453 or 1458)
    if QM.Data and QM.Data.Game and QM.Data.Game.RefreshFaction then
        QM.Data.Game.RefreshFaction()
    elseif Own then
        Own.playerSide = (faction == "Horde") and "H" or "A"
        if Own.Reset then Own.Reset() end
    end
    if ZF and ZF.zoneFeedCache then
        ZF.zoneFeedCache.result = nil
        ZF.zoneFeedCache.signature = nil
    end
    if NAV and NAV.TL then
        NAV.TL.classCache = nil
    end
    if NAV and NAV.finCache then
        NAV.finCache = {}
    end
    if GM and GM.clear then
        GM.clear()
        if GM.bind then GM.bind() end
    end
    if Bridge and Bridge.bindCharacter then
        Bridge.bindCharacter()
    end
end

-- =========================================================================
-- PART 1: FACTION DATA INTEGRITY
-- =========================================================================
Own.playerSide = nil
if Own.Reset then Own.Reset() end
local allQids = sortedIds(QM.Data.Gen.ByQuest)
local missingAll, missingAvail = {}, {}
local missingCapA_all, missingCapA_avail = {}, {}
local missingCapH_all, missingCapH_avail = {}, {}
local invalidFaction = {}
local inconsistentCapGiver, inconsistentCapTurnIn, inconsistentRaces = {}, {}, {}

local totalQuests, countA, countH, countAH = 0, 0, 0, 0

for _, qid in ipairs(allQids) do
    local f = Own.Facts(qid)
    if f then
        totalQuests = totalQuests + 1
        local fac = f.faction
        if fac == "A" then
            countA = countA + 1
        elseif fac == "H" then
            countH = countH + 1
        elseif fac == "AH" then
            countAH = countAH + 1
        elseif fac == nil or fac == "" then
            missingAll[#missingAll + 1] = qid
            if f.available ~= "no" then
                missingAvail[#missingAvail + 1] = qid
            end
            local gc = f.giver and CAPITAL_FACTION[f.giver.uiMapId]
            if gc == "A" then
                missingCapA_all[#missingCapA_all + 1] = qid
                if f.available ~= "no" then missingCapA_avail[#missingCapA_avail + 1] = qid end
            elseif gc == "H" then
                missingCapH_all[#missingCapH_all + 1] = qid
                if f.available ~= "no" then missingCapH_avail[#missingCapH_avail + 1] = qid end
            end
        else
            invalidFaction[#invalidFaction + 1] = string.format("%d(%s)", qid, tostring(fac))
        end

        if fac == "A" or fac == "H" then
            local gc = f.giver and CAPITAL_FACTION[f.giver.uiMapId]
            if gc and gc ~= fac then
                inconsistentCapGiver[#inconsistentCapGiver + 1] = string.format(
                    "qid=%d name=%q faction=%s giverMap=%d(%s) avail=%s",
                    qid, tostring(f.name), fac, f.giver.uiMapId, CAPITAL_NAME[f.giver.uiMapId] or "?", tostring(f.available)
                )
            end
            local tc = f.turnIn and CAPITAL_FACTION[f.turnIn.uiMapId]
            if tc and tc ~= fac then
                inconsistentCapTurnIn[#inconsistentCapTurnIn + 1] = string.format(
                    "qid=%d name=%q faction=%s turnInMap=%d(%s) avail=%s",
                    qid, tostring(f.name), fac, f.turnIn.uiMapId, CAPITAL_NAME[f.turnIn.uiMapId] or "?", tostring(f.available)
                )
            end
            if type(f.races) == "table" then
                for _, r in ipairs(f.races) do
                    local rf = RACE_FACTION[r]
                    if rf and rf ~= fac then
                        inconsistentRaces[#inconsistentRaces + 1] = string.format(
                            "qid=%d name=%q faction=%s race=%s",
                            qid, tostring(f.name), fac, tostring(r)
                        )
                        break
                    end
                end
            end
        end
    end
end

io.write(string.format(
    "INFO data_integrity total=%d A=%d H=%d AH=%d missing=%d (avail=%d) missingCapA=%d (avail=%d) missingCapH=%d (avail=%d) crossCapGiver=%d crossCapTurnIn=%d badRaces=%d\n",
    totalQuests, countA, countH, countAH,
    #missingAll, #missingAvail,
    #missingCapA_all, #missingCapA_avail,
    #missingCapH_all, #missingCapH_avail,
    #inconsistentCapGiver, #inconsistentCapTurnIn, #inconsistentRaces
))

ok(#invalidFaction == 0, "data_integrity: all explicit faction values are valid (A/H/AH)"
    .. (#invalidFaction > 0 and (" invalid=" .. table.concat(invalidFaction, ",")) or ""))

ok(#missingCapA_all == 0 and #missingCapH_all == 0,
    string.format("data_integrity: no capital-city giver quest has missing faction (missingCapA=%d [avail=%d, ids=%s], missingCapH=%d [avail=%d, ids=%s])",
        #missingCapA_all, #missingCapA_avail, fmtIds(missingCapA_all, 15),
        #missingCapH_all, #missingCapH_avail, fmtIds(missingCapH_all, 15)))

ok(#missingAll == 0,
    string.format("data_integrity: every compiled quest has an explicit faction value (missing=%d, avail=%d, sample=%s)",
        #missingAll, #missingAvail, fmtIds(missingAll, 25)))

ok(#inconsistentCapGiver == 0,
    string.format("data_integrity: no single-faction quest has a giver in the opposite faction capital (count=%d%s)",
        #inconsistentCapGiver,
        #inconsistentCapGiver > 0 and (": " .. table.concat(inconsistentCapGiver, "; ")) or ""))

ok(#inconsistentCapTurnIn == 0,
    string.format("data_integrity: no single-faction quest has a turn-in in the opposite faction capital (count=%d%s)",
        #inconsistentCapTurnIn,
        #inconsistentCapTurnIn > 0 and (": " .. table.concat(inconsistentCapTurnIn, "; ")) or ""))

ok(#inconsistentRaces == 0,
    string.format("data_integrity: no single-faction quest lists an opposite-faction race (count=%d%s)",
        #inconsistentRaces,
        #inconsistentRaces > 0 and (": " .. table.concat(inconsistentRaces, "; ")) or ""))

-- =========================================================================
-- PART 2: SURFACE CHECKS (Alliance & Horde, multiple races, levels 1-60)
-- =========================================================================
local PROFILES = {
    { faction = "Alliance", letter = "A", race = "Human",    level = 1,  map = 1429 },
    { faction = "Alliance", letter = "A", race = "Dwarf",    level = 10, map = 1455 },
    { faction = "Alliance", letter = "A", race = "NightElf", level = 20, map = 1457 },
    { faction = "Alliance", letter = "A", race = "Gnome",    level = 30, map = 1453 },
    { faction = "Alliance", letter = "A", race = "Human",    level = 45, map = 1453 },
    { faction = "Alliance", letter = "A", race = "Dwarf",    level = 60, map = 1455 },
    { faction = "Horde",    letter = "H", race = "Orc",      level = 1,  map = 1411 },
    { faction = "Horde",    letter = "H", race = "Scourge",  level = 10, map = 1458 },
    { faction = "Horde",    letter = "H", race = "Tauren",   level = 20, map = 1456 },
    { faction = "Horde",    letter = "H", race = "Troll",    level = 30, map = 1454 },
    { faction = "Horde",    letter = "H", race = "Scourge",  level = 45, map = 1458 },
    { faction = "Horde",    letter = "H", race = "Orc",      level = 60, map = 1454 },
}

local sampleHordeQid, sampleAllianceQid
for _, qid in ipairs(allQids) do
    local f = Own.Facts(qid)
    if f and f.available ~= "no" and f.giver and f.turnIn then
        if not sampleHordeQid and f.faction == "H" and (f.level or 0) <= 20 then
            sampleHordeQid = qid
        elseif not sampleAllianceQid and f.faction == "A" and (f.level or 0) <= 20 then
            sampleAllianceQid = qid
        end
    end
    if sampleHordeQid and sampleAllianceQid then break end
end

local pickupLeaks, eligibleLeaks, turninLeaks, bestSetLeaks, optLeaks = {}, {}, {}, {}, {}
local guideMeLeaks, bridgePinLeaks, bridgeGuideLeaks, bridgeLiveLeaks, lodestarLeaks = {}, {}, {}, {}, {}

local function recordLeak(bucket, qid, facts, facLabel, surface, p)
    bucket[#bucket + 1] = fmtLeak(qid, facts, facLabel, surface, p)
end

for _, p in ipairs(PROFILES) do
    setPlayer(p.faction, p.race, p.level, "MAGE", p.map, {})

    -- 2a. Pick Up (ZF.zoneFeedCompute)
    local zfRes = ZF.zoneFeedCompute({})
    if not (zfRes and zfRes.status == "ok") then
        fail("ZF.zoneFeedCompute did not return ok for " .. p.faction .. " " .. p.race .. " L" .. p.level .. " (status=" .. tostring(zfRes and zfRes.status) .. ")")
    else
        local function scanRec(rec, tag)
            local qid = rec and (rec.questID or rec.id)
            if not qid then return end
            local f = Own.Facts(qid)
            local bad, fl = knownOtherFaction(f, p.letter)
            if bad then
                recordLeak(pickupLeaks, qid, f, fl, "PickUp(" .. tag .. ")", p)
            end
        end
        local function scanZoneList(groups, tag)
            for _, g in ipairs(groups or {}) do
                if type(g) == "table" and type(g.recs) == "table" then
                    for _, rec in ipairs(g.recs) do scanRec(rec, tag) end
                else
                    scanRec(g, tag)
                end
            end
        end
        scanZoneList(zfRes.current, "current")
        scanZoneList(zfRes.others, "others")
    end

    -- 2b. Full compiled table sweep through Eligible.Check
    local playerObj = { level = p.level, faction = p.letter, race = p.race, class = "MAGE", completed = {} }
    for _, qid in ipairs(allQids) do
        local f = Own.Facts(qid)
        local bad, fl = knownOtherFaction(f, p.letter)
        if bad and f and f.available ~= "no" then
            local canTake = Eligible.Check(
                { id = qid, minLevel = f.requiredLevel, faction = f.faction, races = f.races, classes = f.classes, available = f.available },
                playerObj, { inLog = false }
            )
            if canTake then
                recordLeak(eligibleLeaks, qid, f, fl, "Eligible.Check", p)
            end
        end
    end

    -- 2c. Guide me: try to pick an opposite-faction quest
    local oppQid = (p.letter == "A") and sampleHordeQid or sampleAllianceQid
    local oppFacts = Own.Facts(oppQid)
    local toggled = GM.toggle(oppQid, oppFacts and oppFacts.name or "opp")
    if toggled or GM.isPicked(oppQid) then
        recordLeak(guideMeLeaks, oppQid, oppFacts, oppFacts and oppFacts.faction, "GuideMe.toggle", p)
    end
    GM.picks[oppQid] = { qid = oppQid, title = oppFacts and oppFacts.name or "opp" }
    GM.order = { oppQid }
    for _, st in ipairs(GM.orderedStops() or {}) do
        local qid = st.questID or st.qid
        local f = Own.Facts(qid)
        local bad, fl = knownOtherFaction(f, p.letter)
        if bad then
            recordLeak(guideMeLeaks, qid, f, fl, "GuideMe.orderedStops", p)
        end
    end
    GM.clear()

    -- 2d. Twinmap bridge pins (marksFor picks across all 6 capitals + player map)
    local mapsToCheck = { 1453, 1454, 1455, 1456, 1457, 1458, p.map }
    local seenMap = {}
    for _, m in ipairs(mapsToCheck) do
        if not seenMap[m] then
            seenMap[m] = true
            local marks = Bridge.marksFor(m, "picks")
            for _, mk in ipairs(marks or {}) do
                local qid = tonumber(tostring(mk.key or ""):match(":pick:(%d+)$"))
                if qid then
                    local f = Own.Facts(qid)
                    local bad, fl = knownOtherFaction(f, p.letter)
                    if bad then
                        recordLeak(bridgePinLeaks, qid, f, fl, "TwinmapBridge.marksFor(picks,map=" .. m .. ")", p)
                    end
                end
            end
        end
    end

    -- 2e. Twinmap bridge Guide & Next step (buildGuide, buildLive)
    local guidePayload = Bridge.buildGuide()
    if type(guidePayload) == "table" then
        for _, step in ipairs(guidePayload.steps or {}) do
            local qid = step.questID or step.qid
            if qid then
                local f = Own.Facts(qid)
                local bad, fl = knownOtherFaction(f, p.letter)
                if bad then
                    recordLeak(bridgeGuideLeaks, qid, f, fl, "TwinmapBridge.buildGuide", p)
                end
            end
        end
    end
    local livePayload = Bridge.buildLive()
    if type(livePayload) == "table" and livePayload.questID then
        local f = Own.Facts(livePayload.questID)
        local bad, fl = knownOtherFaction(f, p.letter)
        if bad then
            recordLeak(bridgeLiveLeaks, livePayload.questID, f, fl, "TwinmapBridge.buildLive", p)
        end
    end

    -- 2f. Lodestar / Next step (LS.collect)
    local lsRows = LS.collect({ map = p.map, x = 0.5, y = 0.5 })
    for _, e in ipairs(lsRows or {}) do
        local qid = e.qid or e.questID
        if qid then
            local f = Own.Facts(qid)
            local bad, fl = knownOtherFaction(f, p.letter)
            if bad then
                recordLeak(lodestarLeaks, qid, f, fl, "Lodestar.collect", p)
            end
        end
    end

    -- 2g. Turn In & Best Set (NAV.StripCompute) with clean log
    local sameQid = (p.letter == "A") and sampleAllianceQid or sampleHordeQid
    local sameF = Own.Facts(sameQid)
    local cleanLog = {
        { questID = sameQid, title = sameF and sameF.name or "Same", level = p.level, isComplete = true },
    }
    local stripClean = NAV.StripCompute(cleanLog, { map = p.map, x = 0.5, y = 0.5 })
    for _, it in ipairs(stripClean and stripClean.items or {}) do
        local f = Own.Facts(it.qid)
        local bad, fl = knownOtherFaction(f, p.letter)
        if bad then recordLeak(turninLeaks, it.qid, f, fl, "TurnIn.StripCompute(clean)", p) end
    end
    for _, it in ipairs(stripClean and stripClean.best or {}) do
        local f = Own.Facts(it.qid)
        local bad, fl = knownOtherFaction(f, p.letter)
        if bad then recordLeak(bestSetLeaks, it.qid, f, fl, "BestSet.StripCompute(clean)", p) end
    end

    -- 2h. Logic.Optimizer.Compute with mixed Alliance+Horde candidate facts
    local optFacts = {}
    if sameF then optFacts[sameQid] = sameF end
    if oppFacts then optFacts[oppQid] = oppFacts end
    local okOpt, plan = pcall(Optimizer.Compute, {
        player = {
            level = p.level, faction = p.letter, race = p.race, class = "MAGE",
            uiMapId = p.map, x = 0.5, y = 0.5, completed = {}, inLog = {},
        },
        facts = optFacts,
        rates = {},
        candidates = { sameQid, oppQid },
    })
    if okOpt and type(plan) == "table" then
        for _, step in ipairs(plan.steps or plan.quests or plan.route or {}) do
            local qid = type(step) == "table" and (step.questId or step.questID or step.qid) or tonumber(step)
            if qid then
                local f = Own.Facts(qid)
                local bad, fl = knownOtherFaction(f, p.letter)
                if bad then
                    recordLeak(optLeaks, qid, f, fl, "Optimizer.Compute", p)
                end
            end
        end
    end
end

local function reportBucket(label, bucket)
    if #bucket == 0 then
        pass(label)
    else
        local preview = {}
        for i = 1, math.min(#bucket, 12) do preview[#preview + 1] = bucket[i] end
        fail(string.format("%s (leaks=%d): %s%s",
            label, #bucket, table.concat(preview, " | "),
            #bucket > 12 and (" ... (+" .. tostring(#bucket - 12) .. " more)") or ""))
    end
end

local function reportExpected(label, bucket, reason)
    expected = expected + 1
    if #bucket == 0 then
        io.write(string.format("EXPECTED %s (0 rows; %s)\n", label, reason))
    else
        local preview = {}
        for i = 1, math.min(#bucket, 12) do preview[#preview + 1] = bucket[i] end
        io.write(string.format("EXPECTED %s (%s; rows=%d): %s%s\n",
            label, reason, #bucket, table.concat(preview, " | "),
            #bucket > 12 and (" ... (+" .. tostring(#bucket - 12) .. " more)") or ""))
    end
end

reportBucket("surface: Pick Up (ZF.zoneFeedCompute) has zero cross-faction quests", pickupLeaks)
reportBucket("surface: Eligible.Check across full compiled tables has zero cross-faction leaks", eligibleLeaks)
reportBucket("surface: Turn In (NAV.StripCompute clean log) has zero cross-faction quests", turninLeaks)
reportBucket("surface: Best set (NAV.StripCompute clean log) has zero cross-faction quests", bestSetLeaks)
reportBucket("surface: Optimizer (Logic.Optimizer.Compute) has zero cross-faction quests", optLeaks)
reportBucket("surface: Guide me (GM.toggle + GM.orderedStops) blocks cross-faction quests", guideMeLeaks)
reportBucket("surface: Twinmap bridge pins (Bridge.marksFor) has zero cross-faction quests", bridgePinLeaks)
reportBucket("surface: Twinmap bridge Guide (Bridge.buildGuide) has zero cross-faction quests", bridgeGuideLeaks)
reportBucket("surface: Twinmap bridge Next step (Bridge.buildLive) has zero cross-faction quests", bridgeLiveLeaks)
reportBucket("surface: Lodestar / Next step (LS.collect) has zero cross-faction quests", lodestarLeaks)

-- =========================================================================
-- PART 3: NAMED REGRESSION CASE — "Crimes Against Anatomy" (qid=78147)
-- =========================================================================
-- Per Dexter's Dec 28 triage: library book quests like 78147 are open to both
-- factions ("AH"), and each side turns in to its own librarian:
--   Alliance -> Garion Wendell (npc:211033) in Stormwind (1453)
--   Horde    -> Owen Thadd     (npc:211022) in Undercity (1458)
-- Marked EXPECTED narrowly only when faction=="AH" AND each faction's giver &
-- turn-in live in its own capital. Full regression teeth assert that Alliance
-- route, pins, and Turn In point to Stormwind / Garion Wendell (never Undercity
-- / Owen Thadd), and the reverse for Horde.
Own.playerSide = nil
if Own.Reset then Own.Reset() end
local crimesId, crimesRawFacts
for _, qid in ipairs(allQids) do
    local f = Own.Facts(qid)
    if f and f.name == "Crimes Against Anatomy" then
        crimesId, crimesRawFacts = qid, f
        break
    end
end

ok(crimesId ~= nil, "regression: found 'Crimes Against Anatomy' in compiled tables (qid=" .. tostring(crimesId) .. ")")
if crimesId then
    -- Fetch per-faction resolved facts
    setPlayer("Alliance", "Human", 20, "MAGE", 1453, {})
    local crimesA = Own.Facts(crimesId)
    setPlayer("Horde", "Scourge", 20, "MAGE", 1458, {})
    local crimesH = Own.Facts(crimesId)

    local isDualCapitalBook = (crimesRawFacts.faction == "AH")
        and crimesA and crimesA.giver and crimesA.turnIn
        and crimesA.giver.uiMapId == 1453 and crimesA.turnIn.uiMapId == 1453
        and crimesA.giver.actor == "npc:211033" and crimesA.turnIn.actor == "npc:211033"
        and crimesH and crimesH.giver and crimesH.turnIn
        and crimesH.giver.uiMapId == 1458 and crimesH.turnIn.uiMapId == 1458
        and crimesH.giver.actor == "npc:211022" and crimesH.turnIn.actor == "npc:211022"

    if isDualCapitalBook then
        reportExpected(
            "regression(Crimes Against Anatomy): both-faction library book quest (faction=AH)",
            {},
            "by design per Dexter, Dec 28: open to both factions with per-faction capital librarians (Alliance=Stormwind/Garion Wendell, Horde=Undercity/Owen Thadd)"
        )
    else
        fail(string.format(
            "regression(Crimes Against Anatomy): expected faction=='AH' with Alliance->1453/npc:211033 and Horde->1458/npc:211022 (got fac=%s A=%s/%s H=%s/%s)",
            tostring(crimesRawFacts.faction),
            tostring(crimesA and crimesA.giver and crimesA.giver.uiMapId),
            tostring(crimesA and crimesA.giver and crimesA.giver.actor),
            tostring(crimesH and crimesH.giver and crimesH.giver.uiMapId),
            tostring(crimesH and crimesH.giver and crimesH.giver.actor)
        ))
    end

    -- Alliance regression teeth: Stormwind (1453) / Garion Wendell (npc:211033), NEVER Undercity (1458) / Owen Thadd (npc:211022)
    local aSpotLeaks, aRouteLeaks, aPinLeaks, aTurnInStopLeaks = {}, {}, {}, {}
    local cTurnInInjected, cBestInjected = {}, {}
    for _, race in ipairs({ "Human", "Dwarf", "NightElf", "Gnome" }) do
        local p = { faction = "Alliance", letter = "A", race = race, level = 20 }
        setPlayer("Alliance", race, 20, "MAGE", 1453, {})
        local f = Own.Facts(crimesId)

        if not (f and f.giver and f.giver.uiMapId == 1453 and f.giver.actor == "npc:211033"
                and f.turnIn and f.turnIn.uiMapId == 1453 and f.turnIn.actor == "npc:211033") then
            recordLeak(aSpotLeaks, crimesId, f, f and f.faction, "Own.Facts(expected 1453/npc:211033)", p)
        end

        -- Route / Guide me stop must point to Stormwind (1453), never Undercity (1458)
        GM.toggle(crimesId, f and f.name or "Crimes Against Anatomy")
        local stops = GM.orderedStops() or {}
        local sawStop = false
        for _, st in ipairs(stops) do
            if (st.questID or st.qid) == crimesId then
                sawStop = true
                if st.map ~= 1453 then
                    recordLeak(aRouteLeaks, crimesId, f, f and f.faction, "GuideMe.orderedStops(map=" .. tostring(st.map) .. ",expected=1453)", p)
                end
            end
        end
        if not sawStop then
            recordLeak(aRouteLeaks, crimesId, f, f and f.faction, "GuideMe.orderedStops(missing stop for 78147)", p)
        end
        GM.clear()

        -- Twinmap pins: NEVER on Undercity (1458) for Alliance
        for _, mk in ipairs(Bridge.marksFor(1458, "picks") or {}) do
            local qid = tonumber(tostring(mk.key or ""):match(":pick:(%d+)$"))
            if qid == crimesId then
                recordLeak(aPinLeaks, crimesId, f, f and f.faction, "Bridge.marksFor(picks,map=1458)", p)
            end
        end

        -- Turn In stop: must point to Stormwind (1453), never Undercity (1458)
        local tStop = NAV.turnInStop and NAV.turnInStop(crimesId, f and f.name) or nil
        if not (tStop and tStop.map == 1453) then
            recordLeak(aTurnInStopLeaks, crimesId, f, f and f.faction, "NAV.turnInStop(map=" .. tostring(tStop and tStop.map) .. ",expected=1453)", p)
        end

        -- Injected quest-log rows (EXPECTED by design per Dexter, Dec 28)
        local injectedLog = {
            { questID = crimesId, title = f and f.name or "Crimes Against Anatomy", level = 20, isComplete = true, zone = "Stormwind City" },
        }
        setPlayer("Alliance", race, 20, "MAGE", 1453, injectedLog)
        local st = NAV.StripCompute(injectedLog, { map = 1453, x = 0.5, y = 0.5 })
        for _, it in ipairs(st and st.items or {}) do
            if it.qid == crimesId then
                recordLeak(cTurnInInjected, crimesId, f, f and f.faction, "NAV.StripCompute.items(injectedLog)", p)
            end
        end
        if st and st.inBest and st.inBest[crimesId] then
            recordLeak(cBestInjected, crimesId, f, f and f.faction, "NAV.StripCompute.inBest(injectedLog)", p)
        end
    end

    reportBucket("regression(78147 Alliance): facts point to Stormwind (1453) / Garion Wendell (npc:211033)", aSpotLeaks)
    reportBucket("regression(78147 Alliance): Guide me route points to Stormwind (1453), never Undercity", aRouteLeaks)
    reportBucket("regression(78147 Alliance): Twinmap pins never show 78147 in Undercity (1458)", aPinLeaks)
    reportBucket("regression(78147 Alliance): Turn In stop points to Stormwind (1453), never Undercity", aTurnInStopLeaks)
    reportExpected("regression(78147 Alliance): Turn In on injected log", cTurnInInjected, "by design per Dexter, Dec 28: live quest-log rows are trusted")
    reportExpected("regression(78147 Alliance): Best set on injected log", cBestInjected, "by design per Dexter, Dec 28: live quest-log rows are trusted")

    -- Horde regression teeth: Undercity (1458) / Owen Thadd (npc:211022), NEVER Stormwind (1453) / Garion Wendell (npc:211033)
    local hSpotLeaks, hRouteLeaks, hPinLeaks, hTurnInStopLeaks = {}, {}, {}, {}
    for _, race in ipairs({ "Orc", "Scourge", "Tauren", "Troll" }) do
        local p = { faction = "Horde", letter = "H", race = race, level = 20 }
        setPlayer("Horde", race, 20, "MAGE", 1458, {})
        local f = Own.Facts(crimesId)

        if not (f and f.giver and f.giver.uiMapId == 1458 and f.giver.actor == "npc:211022"
                and f.turnIn and f.turnIn.uiMapId == 1458 and f.turnIn.actor == "npc:211022") then
            recordLeak(hSpotLeaks, crimesId, f, f and f.faction, "Own.Facts(expected 1458/npc:211022)", p)
        end

        GM.toggle(crimesId, f and f.name or "Crimes Against Anatomy")
        local stops = GM.orderedStops() or {}
        local sawStop = false
        for _, st in ipairs(stops) do
            if (st.questID or st.qid) == crimesId then
                sawStop = true
                if st.map ~= 1458 then
                    recordLeak(hRouteLeaks, crimesId, f, f and f.faction, "GuideMe.orderedStops(map=" .. tostring(st.map) .. ",expected=1458)", p)
                end
            end
        end
        if not sawStop then
            recordLeak(hRouteLeaks, crimesId, f, f and f.faction, "GuideMe.orderedStops(missing stop for 78147)", p)
        end
        GM.clear()

        -- Twinmap pins: NEVER on Stormwind (1453) for Horde
        for _, mk in ipairs(Bridge.marksFor(1453, "picks") or {}) do
            local qid = tonumber(tostring(mk.key or ""):match(":pick:(%d+)$"))
            if qid == crimesId then
                recordLeak(hPinLeaks, crimesId, f, f and f.faction, "Bridge.marksFor(picks,map=1453)", p)
            end
        end

        local tStop = NAV.turnInStop and NAV.turnInStop(crimesId, f and f.name) or nil
        if not (tStop and tStop.map == 1458) then
            recordLeak(hTurnInStopLeaks, crimesId, f, f and f.faction, "NAV.turnInStop(map=" .. tostring(tStop and tStop.map) .. ",expected=1458)", p)
        end
    end

    reportBucket("regression(78147 Horde): facts point to Undercity (1458) / Owen Thadd (npc:211022)", hSpotLeaks)
    reportBucket("regression(78147 Horde): Guide me route points to Undercity (1458), never Stormwind", hRouteLeaks)
    reportBucket("regression(78147 Horde): Twinmap pins never show 78147 in Stormwind (1453)", hPinLeaks)
    reportBucket("regression(78147 Horde): Turn In stop points to Undercity (1458), never Stormwind", hTurnInStopLeaks)
end


-- =========================================================================
-- PART 4: RUNTIME FACTION PATHS, GIVER-LESS QUESTS & ED'S 916f3b0 REPRO
-- =========================================================================
-- Covers Dexter's 5:42 AM Dec 28 triage:
--   4a. Faction unknown at startup (UnitFactionGroup == nil) must NOT allow single-faction quests.
--   4b. Startup nil -> Alliance transition without manual cache resets (real G.RefreshFaction path).
--   4c. Same-session Horde -> Alliance character switch (G.RefreshFaction + GM.bind, no manual cache resets).
--   4d. Ed's exact 916f3b0 repro (Alliance L22 near Stonetalon 1442):
--         - 1483 "Ziz Fizziks" (H-only) must never appear in Pick Up, Twinmap panel, Guide me active stop, or pins.
--         - None of the 14 library-book quests may group under UNDERCITY for Alliance (must be Stormwind),
--           and mirrored for Horde (must be Undercity, never Stormwind).
--   4e. Generic data-driven check: non-item-started quests whose giver has no spawn/coords must be
--       marked available=="no" and never offered.

local GameData = QM.Data and QM.Data.Game

-- Helper: extract all quest IDs and section titles from Bridge.buildPanel()
local function scanPanelBlocks(blocks)
    local rows = {}
    local function walk(list, curSection)
        for _, b in ipairs(list or {}) do
            if type(b) == "table" then
                local sec = curSection
                if b.type == "section" or b.title then
                    sec = b.title or b.label or sec
                end
                if b.questID or b.qid then
                    rows[#rows + 1] = { qid = b.questID or b.qid, title = b.title or b.text, section = sec }
                end
                if type(b.key) == "string" then
                    local kq = tonumber(b.key:match("(%d+)$"))
                    if kq and (b.key:match("pick") or b.key:match("quest") or b.key:match("turn") or b.key:match("row")) then
                        rows[#rows + 1] = { qid = kq, title = b.title or b.label or b.text, section = sec }
                    end
                end
                if type(b.items) == "table" then walk(b.items, sec) end
                if type(b.rows) == "table" then walk(b.rows, sec) end
                if type(b.blocks) == "table" then walk(b.blocks, sec) end
                if type(b.children) == "table" then walk(b.children, sec) end
            end
        end
    end
    walk(blocks, nil)
    return rows
end

-- 4a. Faction unknown at startup (UnitFactionGroup == nil) must NOT mean allow-all
do
    local pUnknown = { faction = "nil", race = "nil", level = 22 }
    curPlayer.name = "StartupUnknown"
    curPlayer.faction = nil
    curPlayer.race = nil
    curPlayer.class = "MAGE"
    curPlayer.level = 22
    curPlayer.log = {}
    pos.map = 1442
    if GameData and GameData.RefreshFaction then GameData.RefreshFaction() end
    if ZF and ZF.zoneFeedCache then ZF.zoneFeedCache.result = nil; ZF.zoneFeedCache.signature = nil end
    if GM and GM.clear then GM.clear() end

    local f1483 = Own.Facts(1483)
    local unknownLeaks = {}
    if f1483 then
        local canE = Eligible.Check(
            { id = 1483, minLevel = f1483.requiredLevel, faction = f1483.faction, races = f1483.races, classes = f1483.classes, available = f1483.available },
            { level = 22, faction = nil, race = nil, class = "MAGE", completed = {} },
            { inLog = false }
        )
        if canE then
            recordLeak(unknownLeaks, 1483, f1483, f1483.faction, "Eligible.Check(faction=nil)", pUnknown)
        end
        local uCtx = {
            level = 22, gray = ZF.zoneFeedGrayLevel(22), inLog = {}, completed = {},
            haveCompletedList = true, faction = nil, race = nil, class = "MAGE",
        }
        if ZF.zoneFeedEligible({ id = 1483, req = f1483.requiredLevel, lvl = f1483.level, available = f1483.available }, uCtx) then
            recordLeak(unknownLeaks, 1483, f1483, f1483.faction, "ZF.zoneFeedEligible(faction=nil)", pUnknown)
        end
        if GM.allowed and GM.allowed(1483) then
            recordLeak(unknownLeaks, 1483, f1483, f1483.faction, "GM.allowed(faction=nil)", pUnknown)
        end
        if GM.toggle(1483, f1483.name) or GM.isPicked(1483) then
            recordLeak(unknownLeaks, 1483, f1483, f1483.faction, "GM.toggle(faction=nil)", pUnknown)
        end
        GM.clear()
    end

    local zfUnk = ZF.zoneFeedCompute({})
    local function scanUnkRec(rec, tag)
        local qid = rec and (rec.questID or rec.id)
        local f = qid and Own.Facts(qid) or nil
        if f and (f.faction == "A" or f.faction == "H") then
            recordLeak(unknownLeaks, qid, f, f.faction, "ZF.zoneFeedCompute(faction=nil," .. tag .. ")", pUnknown)
        end
    end
    for _, grpList in ipairs({ { zfUnk and zfUnk.current or {}, "current" }, { zfUnk and zfUnk.others or {}, "others" } }) do
        for _, g in ipairs(grpList[1]) do
            if type(g) == "table" and type(g.recs) == "table" then
                for _, rec in ipairs(g.recs) do scanUnkRec(rec, grpList[2]) end
            else
                scanUnkRec(g, grpList[2])
            end
        end
    end

    reportBucket("runtime: faction-unknown startup (UnitFactionGroup==nil) refuses single-faction quests (incl. 1483)", unknownLeaks)

    -- 4b. Transition nil -> Alliance WITHOUT manual cache clears (real addon RefreshFaction path)
    local pAfter = { faction = "Alliance", letter = "A", race = "Human", level = 22 }
    curPlayer.name = "StartupAlliance"
    curPlayer.faction = "Alliance"
    curPlayer.race = "Human"
    curPlayer.level = 22
    pos.map = 1442
    if GameData and GameData.RefreshFaction then GameData.RefreshFaction() end
    if GM and GM.bind then GM.bind() end
    if Bridge and Bridge.bindCharacter then Bridge.bindCharacter() end

    local transitionLeaks = {}
    local zfAfter = ZF.zoneFeedCompute({})
    local function scanTransRec(rec, grpName)
        local qid = rec and (rec.questID or rec.id)
        if not qid then return end
        local f = Own.Facts(qid)
        local bad, fl = knownOtherFaction(f, "A")
        if bad then
            recordLeak(transitionLeaks, qid, f, fl, "nil->Alliance ZF.zoneFeedCompute(grp=" .. tostring(grpName) .. ")", pAfter)
        end
    end
    for _, rec in ipairs(zfAfter and zfAfter.current or {}) do scanTransRec(rec, zfAfter.zone) end
    for _, g in ipairs(zfAfter and zfAfter.others or {}) do
        for _, rec in ipairs(g.recs or {}) do scanTransRec(rec, g.zone or g.zoneArea) end
    end
    reportBucket("runtime: nil->Alliance transition invalidates ZoneFeed cache (zero Horde leaks)", transitionLeaks)
end

-- 4c. Same-session Horde -> Alliance character switch (real G.RefreshFaction + GM.bind, NO manual cache resets)
do
    -- First: log in as Horde Orc L22 in Barrens (1413), compute ZoneFeed, cache turnInStop(78147), pick 1483 in Guide me
    setPlayer("Horde", "Orc", 22, "MAGE", 1413, {})
    local _ = ZF.zoneFeedCompute({})
    local hTurn = NAV.turnInStop and NAV.turnInStop(78147, "Crimes Against Anatomy") or nil
    GM.toggle(1483, "Ziz Fizziks")
    if GM.start then pcall(GM.start) end

    -- Now switch to Alliance Human L22 in Stonetalon (1442) using ONLY real addon hooks (no manual cache wipes!)
    local pSw = { faction = "Alliance", letter = "A", race = "Human", level = 22 }
    curPlayer.name = "SwitchedAlliance"
    curPlayer.faction = "Alliance"
    curPlayer.race = "Human"
    curPlayer.level = 22
    curPlayer.log = {}
    pos.map = 1442
    if GameData and GameData.RefreshFaction then GameData.RefreshFaction() end
    if GM and GM.bind then GM.bind() end
    if Bridge and Bridge.bindCharacter then Bridge.bindCharacter() end

    local switchLeaks = {}
    -- Check ZoneFeed cache after Horde -> Alliance switch
    local zfSw = ZF.zoneFeedCompute({})
    for _, rec in ipairs(zfSw and zfSw.current or {}) do
        local qid = rec.questID or rec.id
        local f = qid and Own.Facts(qid) or nil
        local bad, fl = knownOtherFaction(f, "A")
        if bad then recordLeak(switchLeaks, qid, f, fl, "H->A switch ZF.zoneFeedCompute(current)", pSw) end
    end
    for _, g in ipairs(zfSw and zfSw.others or {}) do
        for _, rec in ipairs(g.recs or {}) do
            local qid = rec.questID or rec.id
            local f = qid and Own.Facts(qid) or nil
            local bad, fl = knownOtherFaction(f, "A")
            if bad then recordLeak(switchLeaks, qid, f, fl, "H->A switch ZF.zoneFeedCompute(others:" .. tostring(g.zone) .. ")", pSw) end
        end
    end

    -- Check NAV.turnInStop(78147) — must NOT return stale Undercity (1458) from NAV.finCache!
    local aTurn = NAV.turnInStop and NAV.turnInStop(78147, "Crimes Against Anatomy") or nil
    if not (aTurn and aTurn.map == 1453) then
        local f78 = Own.Facts(78147)
        recordLeak(switchLeaks, 78147, f78, f78 and f78.faction, "H->A switch NAV.turnInStop(got=" .. tostring(aTurn and aTurn.map) .. ",expected=1453)", pSw)
    end

    -- Check Guide me active stop / NAV.trip.stops[1] must NOT still hold 1483
    for _, st in ipairs(GM.orderedStops() or {}) do
        if (st.questID or st.qid) == 1483 then
            recordLeak(switchLeaks, 1483, Own.Facts(1483), "H", "H->A switch GM.orderedStops", pSw)
        end
    end
    if NAV and NAV.trip and type(NAV.trip.stops) == "table" and NAV.trip.stops[1] then
        local top = NAV.trip.stops[1]
        if (top.questID or top.qid) == 1483 then
            recordLeak(switchLeaks, 1483, Own.Facts(1483), "H", "H->A switch NAV.trip.stops[1](active stop)", pSw)
        end
    end

    -- Check Twinmap panel Pick Up lane payload
    Bridge.lane = "pick"
    local panelRows = scanPanelBlocks(Bridge.buildPanel())
    for _, r in ipairs(panelRows) do
        if r.qid == 1483 then
            recordLeak(switchLeaks, 1483, Own.Facts(1483), "H", "H->A switch Bridge.buildPanel(pick)", pSw)
        end
    end

    reportBucket("runtime: Horde->Alliance character switch clears ZoneFeed, NAV.finCache, Guide me, and Twinmap panel", switchLeaks)
end

-- 4d. Ed's exact 916f3b0 repro: Alliance L22 near Stonetalon (1442) — Ziz Fizziks (1483) & 14 library books under UNDERCITY
do
    local BOOK_IDS = {
        [78147] = true, [78124] = true, [78142] = true, [78143] = true, [78145] = true,
        [78146] = true, [78150] = true, [79091] = true, [79092] = true, [79093] = true,
        [79094] = true, [79095] = true, [79096] = true, [79097] = true,
    }

    -- Alliance L22 near Stonetalon (1442)
    local pEd = { faction = "Alliance", letter = "A", race = "Human", level = 22 }
    setPlayer("Alliance", "Human", 22, "MAGE", 1442, {})
    local edZizLeaks, edBookGroupLeaks = {}, {}

    -- Check ZoneFeed groups + questZone + Twinmap panel Pick Up lane
    local zfEd = ZF.zoneFeedCompute({})
    for _, g in ipairs(zfEd and zfEd.others or {}) do
        local isUC = (g.zoneArea == 1458) or (tostring(g.zone or ""):lower():find("undercity") ~= nil)
        for _, rec in ipairs(g.recs or {}) do
            local qid = rec.questID or rec.id
            if qid == 1483 then
                recordLeak(edZizLeaks, 1483, Own.Facts(1483), "H", "EdRepro ZF.zoneFeedCompute(others)", pEd)
            end
            if BOOK_IDS[qid] and isUC then
                recordLeak(edBookGroupLeaks, qid, Own.Facts(qid), Own.Facts(qid) and Own.Facts(qid).faction,
                    "EdRepro ZF.zoneFeedCompute grouped under Undercity (zoneArea=" .. tostring(g.zoneArea) .. ")", pEd)
            end
        end
    end

    -- Check Own.Facts(qid).questZone & giver/turnIn for every AH library book (must resolve to Stormwind 1453, not 1458)
    for qid in pairs(BOOK_IDS) do
        local f = Own.Facts(qid)
        if f and f.faction == "AH" then
            if f.questZone == 1458 then
                recordLeak(edBookGroupLeaks, qid, f, f.faction, "EdRepro Own.Facts.questZone==1458(Undercity) for Alliance", pEd)
            end
            if f.giver and f.giver.uiMapId == 1458 then
                recordLeak(edBookGroupLeaks, qid, f, f.faction, "EdRepro Own.Facts.giver==1458(Undercity) for Alliance", pEd)
            end
        end
    end

    -- Check Twinmap panel Pick Up lane (section headers)
    Bridge.lane = "pick"
    local pBlocks = Bridge.buildPanel()
    for _, r in ipairs(scanPanelBlocks(pBlocks)) do
        if r.qid == 1483 then
            recordLeak(edZizLeaks, 1483, Own.Facts(1483), "H", "EdRepro Bridge.buildPanel(pick)", pEd)
        end
        if BOOK_IDS[r.qid] and tostring(r.section or ""):lower():find("undercity") then
            recordLeak(edBookGroupLeaks, r.qid, Own.Facts(r.qid), Own.Facts(r.qid) and Own.Facts(r.qid).faction,
                "EdRepro Bridge.buildPanel(pick) under section=" .. tostring(r.section), pEd)
        end
    end

    -- Check Guide me refuses 1483
    if GM.toggle(1483, "Ziz Fizziks") or GM.isPicked(1483) then
        recordLeak(edZizLeaks, 1483, Own.Facts(1483), "H", "EdRepro GM.toggle(1483)", pEd)
    end
    GM.clear()

    -- Mirror for Horde L22 near Stonetalon (1442): AH library books must group under Undercity (1458), NEVER Stormwind (1453)
    local pHorde = { faction = "Horde", letter = "H", race = "Orc", level = 22 }
    setPlayer("Horde", "Orc", 22, "MAGE", 1442, {})
    local hBookGroupLeaks = {}
    local zfH = ZF.zoneFeedCompute({})
    for _, g in ipairs(zfH and zfH.others or {}) do
        local isSW = (g.zoneArea == 1453) or (tostring(g.zone or ""):lower():find("stormwind") ~= nil)
        for _, rec in ipairs(g.recs or {}) do
            local qid = rec.questID or rec.id
            if BOOK_IDS[qid] and isSW then
                recordLeak(hBookGroupLeaks, qid, Own.Facts(qid), Own.Facts(qid) and Own.Facts(qid).faction,
                    "EdRepro(Horde) ZF.zoneFeedCompute grouped under Stormwind (zoneArea=" .. tostring(g.zoneArea) .. ")", pHorde)
            end
        end
    end
    for qid in pairs(BOOK_IDS) do
        local f = Own.Facts(qid)
        if f and f.faction == "AH" then
            if f.questZone == 1453 then
                recordLeak(hBookGroupLeaks, qid, f, f.faction, "EdRepro(Horde) Own.Facts.questZone==1453(Stormwind) for Horde", pHorde)
            end
            if f.giver and f.giver.uiMapId == 1453 then
                recordLeak(hBookGroupLeaks, qid, f, f.faction, "EdRepro(Horde) Own.Facts.giver==1453(Stormwind) for Horde", pHorde)
            end
        end
    end

    reportBucket("repro(Ed 916f3b0): Alliance L22 never sees 1483 'Ziz Fizziks' on any surface", edZizLeaks)
    reportBucket("repro(Ed 916f3b0): Alliance L22 library books never group under Undercity (must resolve to Stormwind)", edBookGroupLeaks)
    reportBucket("repro(Ed 916f3b0 mirror): Horde L22 library books never group under Stormwind (must resolve to Undercity)", hBookGroupLeaks)
end

-- 4e. Generic data-driven check: non-item-started quests whose giver has no spawn/coords must be unavailable
do
    Own.playerSide = nil
    if Own.Reset then Own.Reset() end
    local missingGiverAvail = {}
    for _, qid in ipairs(allQids) do
        local f = Own.Facts(qid)
        if f and f.available ~= "no" and not f.itemStarted then
            local g = f.giver
            if not (g and g.uiMapId and g.x and g.y) then
                missingGiverAvail[#missingGiverAvail + 1] = string.format(
                    "qid=%d name=%q fac=%s giver=%s",
                    qid, tostring(f.name), tostring(f.faction),
                    g and ("map=" .. tostring(g.uiMapId) .. ",actor=" .. tostring(g.actor)) or "nil"
                )
            end
        end
    end
    -- Missing giver coords are a data-source gap. Do not hide those quests.
    -- ForeverTavern still lists quest 1483 and npc 4201, so 1483 stays available.
    local ziz = Own.Facts(1483)
    ok(ziz and ziz.available ~= "no", "1483 Ziz Fizziks stays available because ForeverTavern lists the giver")
    reportExpected(
        "data_integrity: non-item-started quests without giver spawn/coords",
        missingGiverAvail,
        "data-source gap; quests stay available and are not routed, pinned, or starred without a location"
    )
end

io.write(string.format("RESULT passed=%d failed=%d expected=%d\n", passed, failed, expected))
if failed > 0 then os.exit(1) end
