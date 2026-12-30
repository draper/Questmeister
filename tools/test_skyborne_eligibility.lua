-- Skyborne eligibility, single race-faction source, per-race Pick Up parity, and Zones/Global header count consistency.
-- Usage: lua5.1 tools/test_skyborne_eligibility.lua [repo]

dofile((arg[1] or ".") .. "/tools/qm_harness.lua")

-- Add minimal UI methods needed to paint Three Lanes (Zones and Global tabs).
local baseCreate = CreateFrame
function CreateFrame(objType, name, parent, ...)
    local f = baseCreate(objType, name, parent, ...)
    f._parent = parent or UIParent
    f.SetParent = function(self, p) self._parent = p end
    f.GetParent = function(self) return self._parent end
    f.SetStatusBarTexture = dummy
    f.SetStatusBarColor = dummy
    f.SetMinMaxValues = dummy
    f.SetValue = dummy
    f.SetScrollChild = dummy
    f.SetVerticalScroll = dummy
    f.GetVerticalScroll = function() return 0 end
    f.GetVerticalScrollRange = function() return 0 end
    f.EnableMouseWheel = dummy
    f.SetBackdrop = dummy
    f.SetBackdropColor = dummy
    f.SetBackdropBorderColor = dummy
    f.SetWordWrap = dummy
    f.SetMaxLines = dummy
    f.SetNonSpaceWrap = dummy
    f.SetSpacing = dummy
    f.GetStringHeight = function() return 12 end
    f.GetStringWidth = function() return 60 end
    local origCFS = f.CreateFontString
    f.CreateFontString = function(self, ...)
        local fs = origCFS(self, ...)
        fs.SetWordWrap = dummy
        fs.SetMaxLines = dummy
        fs.SetNonSpaceWrap = dummy
        fs.SetSpacing = dummy
        fs.SetFont = dummy
        fs.GetStringHeight = function() return 12 end
        fs.GetStringWidth = function() return 60 end
        return fs
    end
    return f
end

pos.map = 1413; pos.mx = 0.50; pos.my = 0.50; pos.inst = 1
zoneName = "The Barrens"
GetRealmName = function() return "" end

local curLevel, curFac, curRace, curClass = 24, "Alliance", "Skyborne", "MAGE"
UnitLevel = function() return curLevel end
UnitFactionGroup = function() return curFac, curFac end
UnitRace = function() return curRace, curRace end
UnitClass = function() return curClass, curClass end

login(nil)
advance(1, 20)

local Own = qm.Data.Own
local E = qm.Logic.Eligible
local Races = (qm.Data and qm.Data.Races)

-- 1. Single source of truth for race-to-faction mapping.
ok(type(Races) == "table" and type(Races.sideOf) == "function" and type(Races.matches) == "function",
    "QM.Races single source of truth is loaded")
if Races then
    ok(Races.sideOf("Human") == "A" and Races.sideOf("Dwarf") == "A"
        and Races.sideOf("NightElf") == "A" and Races.sideOf("Gnome") == "A",
        "classic Alliance races map to A")
    ok(Races.sideOf("Orc") == "H" and Races.sideOf("Scourge") == "H"
        and Races.sideOf("Tauren") == "H" and Races.sideOf("Troll") == "H",
        "classic Horde races map to H")
    ok(Races.sideOf("Skyborne") == nil, "Skyborne has no single fixed faction (sideOf returns nil)")
    ok(Races.allowedOnSide("Skyborne", "A") == true and Races.allowedOnSide("Skyborne", "H") == true,
        "Skyborne is allowed on both A and H")
    ok(Races.allowedOnSide("Human", "H") == false and Races.allowedOnSide("Orc", "A") == false,
        "classic races are rejected on the opposite faction")
end

-- Helper to check a quest by ID via Eligible.Check.
local function checkQ(qid, level, fac, race, class)
    local f = Own.Facts(qid)
    if not f then return nil, "missing" end
    return E.Check(
        { id = qid, minLevel = f.requiredLevel, faction = f.faction, races = f.races, classes = f.classes, available = f.available },
        { level = level, faction = fac, race = race, class = class, completed = {} },
        { inLog = false }
    )
end

-- 2. Alliance Skyborne: eligible for faction-wide Alliance quests (including Prissy Pain's completed quests).
for _, qid in ipairs({ 12, 13, 14, 64, 65, 102, 1179, 3765 }) do
    local allowed, why = checkQ(qid, 60, "A", "Skyborne", "MAGE")
    ok(allowed == true, "Alliance Skyborne eligible for faction-wide Alliance quest " .. qid .. " (" .. tostring(why) .. ")")
end

-- 3. Horde Skyborne: eligible for faction-wide Horde quests (e.g. 1483), rejected for Alliance quests.
do
    local okH, whyH = checkQ(1483, 60, "H", "Skyborne", "MAGE")
    ok(okH == true, "Horde Skyborne eligible for faction-wide Horde quest 1483 (" .. tostring(whyH) .. ")")
    local okA, whyA = checkQ(1179, 60, "H", "Skyborne", "MAGE")
    ok(okA == false and whyA == "faction", "Horde Skyborne rejected for Alliance quest 1179 (" .. tostring(whyA) .. ")")
    local okA2, whyA2 = checkQ(1483, 60, "A", "Skyborne", "MAGE")
    ok(okA2 == false and whyA2 == "faction", "Alliance Skyborne rejected for Horde quest 1483 (" .. tostring(whyA2) .. ")")
end

-- 4. Unknown faction Skyborne cannot see one-sided faction-wide quests.
do
    local okU1, whyU1 = checkQ(1179, 60, nil, "Skyborne", "MAGE")
    local okU2, whyU2 = checkQ(1483, 60, nil, "Skyborne", "MAGE")
    ok(okU1 == false and whyU1 == "faction", "unknown-faction Skyborne rejected for Alliance quest 1179")
    ok(okU2 == false and whyU2 == "faction", "unknown-faction Skyborne rejected for Horde quest 1483")
end

-- 5. Dynamically find real quests in shipped Data/Gen for:
--    (a) AH with all 8 classic races
--    (b) genuinely race-specific Alliance quest (e.g. NightElf only, Human+Dwarf, Human+Dwarf+NightElf)
--    (c) genuinely race-specific Horde quest (e.g. Scourge only, Orc+Tauren+Troll)
--    (d) Skyborne-specific Alliance quest
local qAll8, qNightElf, qHumanDwarf, qHumanDwarfClass, qScourge, qOrcTaurenTroll, qSkyborneA
for qid in pairs(qm.Data.Gen.ByQuest) do
    local f = Own.Facts(qid)
    if f and f.available ~= "no" and f.races then
        local key = table.concat(f.races, ",")
        if not f.classes then
            if f.faction == "AH" and #f.races == 8 and not qAll8 then qAll8 = qid end
            if f.faction == "A" and key == "NightElf" and not qNightElf then qNightElf = qid end
            if f.faction == "H" and key == "Scourge" and not qScourge then qScourge = qid end
            if f.faction == "H" and key == "Orc,Tauren,Troll" and not qOrcTaurenTroll then qOrcTaurenTroll = qid end
            if f.faction == "A" and key == "Skyborne" and not qSkyborneA then qSkyborneA = qid end
        end
        if f.faction == "A" and key == "Human,Dwarf" and not qHumanDwarf then
            qHumanDwarf = qid
            qHumanDwarfClass = (f.classes and f.classes[1]) or "MAGE"
        end
    end
end
ok(qAll8 ~= nil, "found AH 8-race quest in shipped data (" .. tostring(qAll8) .. ")")
if qAll8 then
    ok(checkQ(qAll8, 60, "A", "Skyborne", "MAGE") == true, "Alliance Skyborne eligible for AH 8-race quest " .. qAll8)
    ok(checkQ(qAll8, 60, "H", "Skyborne", "MAGE") == true, "Horde Skyborne eligible for AH 8-race quest " .. qAll8)
end
ok(qNightElf ~= nil and qHumanDwarf ~= nil, "found race-specific Alliance quests (" .. tostring(qNightElf) .. ", " .. tostring(qHumanDwarf) .. ")")
if qNightElf then
    local a, w = checkQ(qNightElf, 60, "A", "Skyborne", "MAGE")
    ok(a == false and w == "race", "Alliance Skyborne rejected for NightElf-only quest " .. qNightElf)
    ok(checkQ(qNightElf, 60, "A", "NightElf", "MAGE") == true, "NightElf eligible for NightElf-only quest " .. qNightElf)
end
if qHumanDwarf then
    local a, w = checkQ(qHumanDwarf, 60, "A", "Skyborne", qHumanDwarfClass)
    ok(a == false and w == "race", "Alliance Skyborne rejected for Human,Dwarf quest " .. qHumanDwarf)
    ok(checkQ(qHumanDwarf, 60, "A", "Human", qHumanDwarfClass) == true, "Human eligible for Human,Dwarf quest " .. qHumanDwarf)
end
ok(qScourge ~= nil and qOrcTaurenTroll ~= nil, "found race-specific Horde quests (" .. tostring(qScourge) .. ", " .. tostring(qOrcTaurenTroll) .. ")")
if qScourge then
    local a, w = checkQ(qScourge, 60, "H", "Skyborne", "MAGE")
    ok(a == false and w == "race", "Horde Skyborne rejected for Scourge-only quest " .. qScourge)
end
if qOrcTaurenTroll then
    local a, w = checkQ(qOrcTaurenTroll, 60, "H", "Skyborne", "MAGE")
    ok(a == false and w == "race", "Horde Skyborne rejected for Orc,Tauren,Troll quest " .. qOrcTaurenTroll)
    ok(checkQ(qOrcTaurenTroll, 60, "H", "Orc", "MAGE") == true, "Orc eligible for Orc,Tauren,Troll quest " .. qOrcTaurenTroll)
end
if qSkyborneA then
    ok(checkQ(qSkyborneA, 60, "A", "Skyborne", "MAGE") == true, "Alliance Skyborne eligible for Skyborne-only quest " .. qSkyborneA)
    local aD, wD = checkQ(qSkyborneA, 60, "A", "Dwarf", "MAGE")
    ok(aD == false and wD == "race", "Dwarf rejected for Skyborne-only quest " .. qSkyborneA)
    local aH, wH = checkQ(qSkyborneA, 60, "H", "Skyborne", "MAGE")
    ok(aH == false and wH == "faction", "Horde Skyborne rejected for Alliance Skyborne quest " .. qSkyborneA)
end

-- 6. Dungeons race filter: Skyborne gets faction dungeon quests, stays excluded from race-specific ones (1049: Orc,Tauren,Troll).
do
    local dgH = qm.Dungeons.collectForLane("pick", { level = 32, faction = "H", race = "Skyborne", class = "MAGE", logRows = {} })
    ok(dgH ~= nil and dgH.questCount > 0, "Horde Skyborne sees dungeon quests at level 32 (" .. tostring(dgH and dgH.questCount) .. ")")
    ok(dgH == nil or not dgH.qids[1049], "Horde Skyborne does not see Orc/Tauren/Troll-only dungeon quest 1049")
    local dgOrc = qm.Dungeons.collectForLane("pick", { level = 32, faction = "H", race = "Orc", class = "MAGE", logRows = {} })
    ok(dgOrc ~= nil and dgOrc.qids[1049] == true, "control: Orc sees dungeon quest 1049 at level 32")
end

-- 7. Per-race Pick Up count parity (no race collapses vs the other races of its faction) + 0 opposite-faction picks.
local function pickCountFor(facName, sideCode, raceToken)
    curLevel, curFac, curRace, curClass = 24, facName, raceToken, "MAGE"
    qm.ZF.zoneFeedCache.signature = nil
    qm.ZF.zoneFeedCache.result = nil
    local list = qm.NAV.TL.globalPicks({}, false) or {}
    local opp = 0
    local oppSide = (sideCode == "A") and "H" or "A"
    for _, rec in ipairs(list) do
        local f = Own.Facts(rec.questID)
        if f and f.faction == oppSide then opp = opp + 1 end
    end
    return #list, opp
end

local function checkParity(facName, sideCode, races)
    local counts = {}
    local maxClassic = 0
    for _, r in ipairs(races) do
        local n, opp = pickCountFor(facName, sideCode, r)
        counts[r] = n
        ok(opp == 0, facName .. " " .. r .. " has 0 opposite-faction picks (got " .. opp .. " of " .. n .. ")")
        if r ~= "Skyborne" and n > maxClassic then maxClassic = n end
    end
    ok(maxClassic >= 20, facName .. " baseline Pick Up count is substantial (" .. maxClassic .. ")")
    local floor = math.floor(maxClassic * 0.75)
    for _, r in ipairs(races) do
        ok(counts[r] >= floor, facName .. " " .. r .. " Pick Up count does not collapse (" .. counts[r] .. " >= " .. floor .. ", max classic " .. maxClassic .. ")")
    end
end

checkParity("Alliance", "A", { "Human", "Dwarf", "NightElf", "Gnome", "Skyborne" })
checkParity("Horde", "H", { "Orc", "Scourge", "Tauren", "Troll", "Skyborne" })

-- 7b. Faction inference: dual-faction races neither set nor cancel a faction.
do
    local R = qm.Data and qm.Data.Races
    if R and R.inferFaction then
        ok(R.inferFaction({ "Human", "Skyborne" }) == "A", "{Human, Skyborne} infers Alliance")
        ok(R.inferFaction({ "Skyborne", "Troll" }) == "H", "{Skyborne, Troll} infers Horde")
        ok(R.inferFaction({ "Skyborne" }) == nil, "{Skyborne} alone stays ambiguous")
        ok(R.inferFaction({ "Human", "Orc", "Skyborne" }) == nil, "{Human, Orc, Skyborne} stays ambiguous")
        ok(R.inferFaction({ "Human", "NoSuchRace" }) == nil, "an unknown race leaves the faction unknown")
    else
        ok(false, "Races.inferFaction is available")
    end
    local py = io.popen("python3 -c \"import sys; sys.path.insert(0, '" .. (arg[1] or ".") .. "/tools'); import build_data_tier as b; print(b.faction_sides(['Human','Skyborne']) == {'A'}, b.faction_sides(['Skyborne','Troll']) == {'H'}, b.faction_sides(['Skyborne']) == set(), b.faction_sides(['Human','Orc','Skyborne']) == {'A','H'}, b.faction_sides(['Human','NoSuchRace']) == {'?'}, 'Skyborne' not in b.SIDE_RACES['A'], 'Skyborne' not in b.SIDE_RACES['H'])\"")
    local line = py and py:read("*l") or ""
    if py then py:close() end
    ok(line == "True True True True True True True", "builder inference and faction-wide lists follow Data/Races.lua (" .. tostring(line) .. ")")
end

-- 7c. Old TOC after /reload: Data/Races.lua not loaded. Eligibility falls back to membership and does not error.
do
    local saved = qm.Data.Races
    qm.Data.Races = nil
    local f = Own.Facts(1179)
    -- Facts are cached; use the compiled list shape directly.
    local races = { "Human", "Dwarf", "NightElf", "Gnome" }
    local okCall, res = pcall(E.Check, { id = 1179, minLevel = 1, faction = "A", races = races }, { level = 60, faction = "A", race = "Skyborne", class = "MAGE", completed = {} }, { inLog = false })
    ok(okCall and res == false, "without the race table, an unmarked faction-wide list falls back to membership without error (" .. tostring(res) .. ")")
    local okCall2, res2 = pcall(E.Check, { id = 1179, minLevel = 1, faction = "A", races = races }, { level = 60, faction = "A", race = "Dwarf", class = "MAGE", completed = {} }, { inLog = false })
    ok(okCall2 and res2 == true, "without the race table, a listed race stays eligible")
    qm.Data.Races = saved
    local _ = f
end

-- 8. Zones vs Global header count consistency (the 21 vs 1 bug):
--    With includeDungeonQuests = false (default), Zones header "N to pick up" must equal the sum
--    of the visible zone header counts (not silently inflate by collapsed DUNGEONS rows), and
--    Global header "N to pick up" must equal the All quests count.
do
    local origGetMapInfo = C_Map.GetMapInfo
    C_Map.GetMapInfo = function(id)
        if id == 1413 then return { name = "The Barrens", mapID = id } end
        return { name = "Zone " .. tostring(id), mapID = id }
    end
    curLevel, curFac, curRace, curClass = 24, "Alliance", "Skyborne", "MAGE"
    qm.ZF.zoneFeedCache.signature = nil
    qm.ZF.zoneFeedCache.result = nil
    local T = qm.NAV.TL
    T.ensure()
    T.frame:Show()
    T.tab = "zones"
    T.paintInner()
    local zonesPicks = T.lastCounts and T.lastCounts.picks or -1
    local zonesSummary = T.frame.summary:GetText() or ""
    local sumZoneHeaders = 0
    local dgShown = false
    for _, r in ipairs(T.pools.pick or {}) do
        if r:IsShown() and r.tlHeader then
            local hk = tostring(r.tlHeader)
            if hk:find("^zone:") then
                local num = tonumber((r.info:GetText() or ""):match("(%d+)")) or 0
                sumZoneHeaders = sumZoneHeaders + num
            elseif hk:find("dungeons") then
                dgShown = true
            end
        end
    end
    local dgPick = qm.Dungeons.collectForLane("pick", { logRows = {} })
    ok(dgShown and dgPick and dgPick.questCount >= 10,
        "DUNGEONS group is drawn in Zones Pick Up with >=10 dungeon quests (" .. tostring(dgPick and dgPick.questCount) .. ")")
    ok(zonesPicks > 0 and zonesPicks == sumZoneHeaders,
        "Zones header 'to pick up' equals sum of visible zone header counts (" .. zonesPicks .. " == " .. sumZoneHeaders .. ")")
    ok(zonesSummary:find(tostring(zonesPicks) .. " to pick up", 1, true) ~= nil,
        "Zones summary text shows " .. zonesPicks .. " to pick up")

    T.tab = "global"
    T.paintInner()
    local globalPicks = T.lastCounts and T.lastCounts.picks or -1
    local globalSummary = T.frame.summary:GetText() or ""
    local globalHeadCount = -1
    for _, r in ipairs(T.pools.pick or {}) do
        if r:IsShown() and r.tlHeader == "global:" then
            globalHeadCount = tonumber((r.info:GetText() or ""):match("(%d+)")) or -1
        end
    end
    ok(globalPicks > 0 and globalPicks == globalHeadCount,
        "Global header 'to pick up' equals All quests header count (" .. globalPicks .. " == " .. globalHeadCount .. ")")
    ok(globalSummary:find(tostring(globalPicks) .. " to pick up", 1, true) ~= nil,
        "Global summary text shows " .. globalPicks .. " to pick up")
    C_Map.GetMapInfo = origGetMapInfo
end

-- 9. Dungeon quests included: a dungeon quest listed in a zone group moves to DUNGEONS.
--    The Zones header must still equal the sum of the zone header counts the player sees.
do
    local names = { [1413] = "The Barrens", [1439] = "Darkshore", [1412] = "Mulgore", [1429] = "Elwynn Forest" }
    local baseInfo = C_Map.GetMapInfo
    C_Map.GetMapInfo = function(m)
        if names[m] then return { mapID = m, name = names[m], mapType = 3, parentMapID = 1414 } end
        return baseInfo(m)
    end
    local d = qm.db()
    d.settings = d.settings or {}
    d.settings.includeDungeonQuests = true
    curLevel, curFac, curRace, curClass = 30, "Alliance", "Dwarf", "MAGE"
    UnitLevel = function() return curLevel end
    pos.map = 1413; zoneName = "The Barrens"
    fire("ZONE_CHANGED_NEW_AREA"); fire("QUEST_LOG_UPDATE"); advance(1, 20)
    qm.ZF.zoneFeedCache.signature = nil
    qm.ZF.zoneFeedCache.result = nil
    local T = qm.NAV.TL
    T.tab = "zones"
    T.paintInner()
    local zonesPicks = T.lastCounts and T.lastCounts.picks or -1
    local sumZoneHeaders = 0
    for _, r in ipairs(T.pools.pick or {}) do
        if r:IsShown() and r.tlHeader and tostring(r.tlHeader):find("^zone:") then
            sumZoneHeaders = sumZoneHeaders + (tonumber((r.info:GetText() or ""):match("(%d+)")) or 0)
        end
    end
    local dg = qm.Dungeons.collectForLane("pick", { logRows = {} })
    qm.ZF.otherZonesOverride = 99
    local groups = qm.prepareQuestLogGroups()
    qm.ZF.otherZonesOverride = nil
    local moved = 0
    for _, g in ipairs(groups) do
        for _, rec in ipairs(g.recs or {}) do
            if rec.available and dg and dg.qids and dg.qids[rec.questID] then moved = moved + 1 end
        end
    end
    ok(qm.dungeonQuestsIncluded() == true and moved > 0,
        "dungeon quests on: a dungeon quest is listed in a zone group and moves to DUNGEONS (moved " .. moved .. ")")
    ok(zonesPicks == sumZoneHeaders,
        "dungeon quests on: Zones header 'to pick up' equals sum of visible zone header counts (" .. zonesPicks .. " == " .. sumZoneHeaders .. ")")
    d.settings.includeDungeonQuests = false
    C_Map.GetMapInfo = baseInfo
end

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
io.write("OK skyborne-eligibility\n")
