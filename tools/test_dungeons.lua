-- Dungeons: verified dungeon quest data and the DUNGEONS group / level-up notice engine.
-- Usage: lua5.1 tools/test_dungeons.lua <repo>
local REPO = arg[1] or "."
local passed, failed = 0, 0
local function ok(c, m)
    if c then passed = passed + 1 else failed = failed + 1 io.write("FAIL ", m, "\n") end
end

local globalsBefore = {}
for k in pairs(_G) do globalsBefore[k] = true end

local QM = {}
local function load(rel)
    local f, e = loadfile(REPO .. "/Questmeister/" .. rel)
    assert(f, e)
    f("Questmeister", QM)
end

-- Compiled quest tables, the source of truth for the data checks.
load("Data/Gen/Manifest.lua")
load("Data/Gen/Lookups.lua")
for _, z in ipairs(QM.Data.Gen.Manifest.zones) do load("Data/Gen/Zone_" .. z .. ".lua") end
load("Data/Sources/Own.lua")
local Own = QM.Data.Own

load("Attunements.lua")
local attuneGlobal = QM_ATTUNEMENTS
local leaked = {}
for k in pairs(_G) do
    if not globalsBefore[k] and k ~= "QM_ATTUNEMENTS" then leaked[#leaked + 1] = k end
end
globalsBefore.QM_ATTUNEMENTS = true

load("DungeonData.lua")
load("Dungeons.lua")
for k in pairs(_G) do
    if not globalsBefore[k] then leaked[#leaked + 1] = k end
end
ok(#leaked == 0, "loading the files leaks no globals (" .. table.concat(leaked, ",") .. ")")

local DG, DD = QM.Dungeons, QM.DungeonData
ok(type(DG) == "table" and type(DD) == "table" and type(DD.list) == "table" and #DD.list > 0, "engine and data load")

-- Helpers
local function join(t) local o = {} for _, v in ipairs(t or {}) do o[#o + 1] = tostring(v) end return table.concat(o, ",") end
local function csv(t) return join(t) end
local FULL = { A = "Human,Dwarf,NightElf,Gnome", H = "Orc,Scourge,Tauren,Troll" }

-- 1. Data integrity against the compiled tables
local keys, seenQuest, total = {}, {}, 0
local evidence = {}
for qid in pairs(QM.Data.Gen.ByQuest) do
    local f = Own.Facts(qid)
    if f then
        for _, spot in ipairs({ f.giver, f.turnIn }) do
            if spot and spot.actor and f.objectiveLines then
                local npc = tonumber(spot.actor:match("^npc:(%d+)$"))
                if npc then
                    evidence[npc] = evidence[npc] or {}
                    evidence[npc][#evidence[npc] + 1] = f.objectiveLines
                end
            end
        end
    end
end

for _, d in ipairs(DD.list) do
    ok(type(d.key) == "string" and not keys[d.key], "dungeon key unique: " .. tostring(d.key))
    keys[d.key] = true
    ok(type(d.name) == "string" and d.name ~= "", d.key .. " has a name")
    ok(type(d.lo) == "number" and type(d.hi) == "number" and d.lo >= 1 and d.lo <= d.hi and d.hi <= 60, d.key .. " has a valid level range")
    ok(DD.maps[d.entranceMap] ~= nil and d.entrance ~= "", d.key .. " entrance zone is known")
    ok(#d.quests > 0, d.key .. " lists quests")
    local minReq, maxLvl = 99, 0
    for _, q in ipairs(d.quests) do
        total = total + 1
        local tag = d.key .. " " .. q.id
        ok(not seenQuest[q.id], tag .. " appears under one dungeon only")
        seenQuest[q.id] = d.key
        local f = Own.Facts(q.id)
        ok(f ~= nil, tag .. " exists in Data/Gen")
        if f then
            ok(f.tag == "dungeon", tag .. " is tagged dungeon in Data/Gen (" .. tostring(f.tag) .. ")")
            ok(f.name == q.name, tag .. " name matches (" .. tostring(f.name) .. ")")
            ok(f.level == q.lvl and f.requiredLevel == q.req, tag .. " levels match")
            local fac = f.faction
            ok((fac == "AH" and q.f == "B") or fac == q.f, tag .. " faction matches (" .. tostring(fac) .. " vs " .. q.f .. ")")
            local npc = f.giver and f.giver.actor and tonumber(f.giver.actor:match("^npc:(%d+)$"))
            ok(npc ~= nil and npc == q.npc, tag .. " giver NPC id matches")
            ok(f.giver and f.giver.uiMapId == q.map, tag .. " giver map matches")
            ok(join(f.prereqsAll) == join(q.pre), tag .. " prerequisites match (" .. join(f.prereqsAll) .. ")")
            ok(join(f.prereqsAny) == join(q.any), tag .. " any-of prerequisites match")
            ok(join(f.classes) == (q.class or ""), tag .. " class matches")
            local races = f.races and csv(f.races) or ""
            local want = q.races and csv(q.races) or ((q.f == "A" or q.f == "H") and FULL[q.f] or "")
            ok(races == want or (races == "" and want == ""), tag .. " races match (" .. races .. ")")
            for _, p in ipairs(q.pre or {}) do ok(Own.Facts(p) ~= nil, tag .. " prerequisite " .. p .. " exists in Data/Gen") end
            for _, p in ipairs(q.any or {}) do ok(Own.Facts(p) ~= nil, tag .. " any-of prerequisite " .. p .. " exists in Data/Gen") end
            ok(q.req <= d.hi, tag .. " pick-up level is inside the dungeon range")
            ok(q.lvl >= q.req, tag .. " quest level is not below its pick-up level")
            if q.req < minReq then minReq = q.req end
            if q.lvl > maxLvl then maxLvl = q.lvl end
        end
        ok(q.town ~= nil and q.town ~= "", tag .. " has a town")
        ok(q.inside or DD.maps[q.map] == q.town or q.town == "Bristleback Retreat" or q.town == "Forlorn Gardens", tag .. " town matches its map")
        ok(not q.inside or q.town == "Inside " .. d.name, tag .. " inside giver reads 'Inside <dungeon>'")
        ok(q.inside or DD.maps[q.map] ~= nil or q.map == 2652, tag .. " outside giver has a named map")
        ok(DG.travelNote(q, d) ~= "", tag .. " has a travel note")
        ok(DG.giverName(q) ~= "", tag .. " has a giver label")
        local name = DD.npcs[q.npc]
        if name then
            local hit = false
            for _, text in ipairs(evidence[q.npc] or {}) do
                if text:find(name, 1, true) then hit = true break end
            end
            ok(hit, tag .. " giver name '" .. name .. "' is named in the compiled quest text for NPC " .. q.npc)
        end
        ok(not (attuneGlobal and attuneGlobal[q.id]), tag .. " is not an attunement quest")
    end
    if d.rangeSource == "quests" then
        ok(d.lo == minReq and d.hi == maxLvl, d.key .. " range follows its quests (" .. d.lo .. "-" .. d.hi .. " vs " .. minReq .. "-" .. maxLvl .. ")")
        ok(d.forever == true, d.key .. " quest-derived ranges are for WoW Forever dungeons")
    else
        ok(d.rangeSource == "curated", d.key .. " range source is named")
    end
end
ok(total == 239, "239 dungeon quests in the data (" .. total .. ")")
ok(#DD.list == 23, "23 dungeons (" .. #DD.list .. ")")
for npc, name in pairs(DD.npcs) do
    ok(type(name) == "string" and name ~= "", "NPC " .. npc .. " has a name")
end

-- Samples named in the design notes
local gno = DG.find("gnomer")
local names = {}
for _, q in ipairs(gno.quests) do names[q.name] = true end
ok(names["Data Rescue"] and names["Rig Wars"] and names["Save Techbot's Brain!"] and names["Essential Artificials"], "Gnomeregan holds the sample quests")
ok(DG.rangeText(gno) == "26\226\128\14734", "range uses an en dash: " .. DG.rangeText(gno))
ok(DG.find("nothing") == nil, "unknown dungeon key is nil")

-- 2. Group collection
QUESTMEISTER_DB = { settings = {} }
local base = { faction = "A", class = "WARRIOR", race = "Human", level = 30, inCombat = false }
local function opts(extra)
    local o = {}
    for k, v in pairs(base) do o[k] = v end
    for k, v in pairs(extra or {}) do o[k] = v end
    return o
end
local function keysOf(c) local t = {} for _, g in ipairs(c and c.groups or {}) do t[#t + 1] = g.key end return table.concat(t, ",") end
local function groupOf(c, key) for _, g in ipairs(c and c.groups or {}) do if g.key == key then return g end end end

local c = DG.collect(opts({ completed = { [2930] = true }, log = { [2922] = true } }))
ok(keysOf(c) == "bfd,dalaran,excav,stock,gnomer,rfk,sm", "level 30 Alliance: dungeons in range (" .. keysOf(c) .. ")")
ok(c.inRange == 7 and DG.badgeText(c) == "7 in range", "badge counts the dungeons: " .. DG.badgeText(c))
local g = groupOf(c, "gnomer")
ok(g.picked == 2 and g.total == 12, "Gnomeregan: 2 of 12 (" .. g.picked .. " of " .. g.total .. ")")
ok(g.header == "Gnomeregan \194\183 26\226\128\14734 \194\183 2 of 12 picked up" and DG.headerText(g) == g.header, "sub-header text: " .. g.header)
ok(DG.headerText(g, true):find("|cffA58BFF26\226\128\14734|r", 1, true) ~= nil, "colored header puts the range in violet")
ok(DG.progressText(g) == "2 / 12", "progress pill text " .. DG.progressText(g))
ok(g.rows[#g.rows].picked and g.rows[#g.rows - 1].picked and not g.rows[1].picked, "picked rows sort last")
local lastUnpicked
for _, r in ipairs(g.rows) do if not r.picked then lastUnpicked = r end end
ok(g.rows[1].cost == 0 and lastUnpicked.cost == 1, "unpicked rows sort by travel cost first")
local prevCost, prevLvl, sorted = -1, 0, true
for _, r in ipairs(g.rows) do
    if not r.picked then
        if r.cost < prevCost or (r.cost == prevCost and r.level < prevLvl) then sorted = false end
        prevCost, prevLvl = r.cost, r.level
    end
end
ok(sorted, "unpicked rows run by travel cost, then level")
local row
for _, r in ipairs(g.rows) do if r.qid == 2930 then row = r end end
ok(row.chip == "L30" and row.giver == "Master Mechanic Castpipe" and row.town == "Ironforge" and row.travel == "Travel to Dun Morogh" and row.status == "picked", "pickup row carries chip, giver, town and travel note")
local byId = {}
for _, r in ipairs(g.rows) do byId[r.qid] = r end
ok(byId[2926].status == "locked" and byId[2926].town == "Dun Morogh" and byId[2926].travel == "Near the entrance", "prerequisite-locked row stays listed, near the entrance")
ok(byId[2923].status == "ready" and byId[2923].giver == "Quest giver", "a giver the compiled text does not name shows the fallback label")
ok(g.ready == 7, "7 Gnomeregan quests ready (" .. g.ready .. ")")
ok(DG.collapsedSummary(g) == "Darnassus, Ironforge, Stonetalon Mountains, Stormwind City & Stranglethorn Vale \194\183 7 quests ready", "collapsed summary: " .. tostring(DG.collapsedSummary(g)))
local sm = groupOf(c, "sm")
ok(DG.collapsedSummary(sm) == "Alterac Mountains & Ironforge \194\183 2 quests ready", "two towns joined with &: " .. tostring(DG.collapsedSummary(sm)))

-- Early (level too low) and prerequisites
local early = groupOf(c, "sm")
local smRows = {}
for _, r in ipairs(early.rows) do smRows[r.qid] = r end
ok(smRows[1053].status == "early", "a quest above the player's level is early, not ready")
c = DG.collect(opts({ level = 34, completed = { [1052] = true } }))
ok(groupOf(c, "sm") ~= nil, "level 34: Scarlet Monastery still in range")
local sm34 = {}
for _, r in ipairs(groupOf(c, "sm").rows) do sm34[r.qid] = r end
ok(sm34[1053].status == "ready", "finishing the prerequisite unlocks the pickup")
ok(keysOf(c) == "gnomer,rfk,sm", "level 34 drops dungeons whose range ended (" .. keysOf(c) .. ")")
c = DG.collect(opts({ level = 34 }))
local sm34b = {}
for _, r in ipairs(groupOf(c, "sm").rows) do sm34b[r.qid] = r end
ok(sm34b[1053].status == "locked", "an open prerequisite keeps the pickup locked")
ok(DG.collect(opts({ level = 5 })) == nil, "no dungeon in range: no group")

-- Faction, class, race
c = DG.collect(opts({ faction = "H", race = "Orc" }))
local hg = groupOf(c, "gnomer")
ok(hg.total == 4 and hg.ready == 3, "Horde Gnomeregan: 4 quests, 3 ready (" .. hg.total .. "/" .. hg.ready .. ")")
ok(groupOf(c, "stock") == nil, "Horde does not see the Alliance-only Stockade")
c = DG.collect(opts({ level = 25, class = "PALADIN" }))
ok(groupOf(c, "bfd").total == 6, "Paladin sees the class quest in Blackfathom Deeps (" .. groupOf(c, "bfd").total .. ")")
c = DG.collect(opts({ level = 25 }))
ok(groupOf(c, "bfd").total == 5, "other classes do not")
c = DG.collect(opts({ faction = "H", race = "Troll", level = 38 }))
ok(groupOf(c, "sm") ~= nil, "race-limited rows filter by race without hiding the group")

-- Collapse state persists in the saved settings
ok(DG.closed() == false, "group starts open")
DG.setClosed(true)
ok(QUESTMEISTER_DB.settings.dungeonsClosed == true and DG.closed(), "group collapse is saved in settings.dungeonsClosed")
DG.setClosed(false)
ok(QUESTMEISTER_DB.settings.dungeonsClosed == false and not DG.closed(), "group can reopen")
ok(DG.isCollapsed("gnomer"), "dungeons start collapsed")
DG.setCollapsed("gnomer", false)
ok(not DG.isCollapsed("gnomer") and QUESTMEISTER_DB.settings.dungeonsCollapsed.gnomer == false, "expanding a dungeon is saved per dungeon")
c = DG.collect(opts({}))
ok(groupOf(c, "gnomer").collapsed == false and groupOf(c, "sm").collapsed == true, "collected groups carry their collapse state")
DG.setCollapsed("gnomer", true)
ok(DG.isCollapsed("gnomer") and QUESTMEISTER_DB.settings.dungeonsCollapsed.gnomer == true, "collapsing it again is saved")

-- 3. Level-up notice
local function fresh(db)
    QUESTMEISTER_DB = db or { settings = {} }
    DG.reset()
end
local charName, realm = "Tester", "Realm"
UnitName = function() return charName end
GetRealmName = function() return realm end
ok(DG.charKey() == "Tester-Realm", "character key is name-realm")

ok(DG.noticeText("Scarlet Monastery", 4) == "Scarlet Monastery is in range \194\183 4 quests to pick up", "notice text, plural")
ok(DG.noticeText("Scarlet Monastery", 1) == "Scarlet Monastery is in range \194\183 1 quest to pick up", "notice text, singular")
ok(DG.eyebrowText(30) == "LEVEL 30 \194\183 DUNGEON UNLOCKED", "eyebrow text")

fresh()
local seen = {}
DG.onNotice = function(n) seen[#seen + 1] = n end
local shown = DG.onLevelUp(30, opts({ prevLevel = 29 }))
ok(#shown == 1 and shown[1].key == "sm", "level 30 raises Scarlet Monastery only (" .. #shown .. ")")
ok(shown[1].text == "Scarlet Monastery is in range \194\183 2 quests to pick up" and shown[1].count == 2, "notice text counts the ready quests: " .. tostring(shown[1] and shown[1].text))
ok(shown[1].eyebrow == "LEVEL 30 \194\183 DUNGEON UNLOCKED" and shown[1].buttons[1] == "Show" and shown[1].buttons[2] == "Later", "notice carries the eyebrow and the Show and Later buttons")
ok(#seen == 1 and seen[1] == shown[1] and #DG.active == 1, "the notice hook fires once and the notice is active")
ok(DG.noticed("sm") and QUESTMEISTER_DB.dungeons.noticed["Tester-Realm"].sm == 30, "the dungeon is recorded for this character")

-- Show opens the group and the sub-header
DG.setClosed(true)
local focus = DG.show("sm")
ok(focus and focus.group == "quest:dungeons" and focus.dungeon == "sm", "Show reports where to scroll")
ok(not DG.closed() and not DG.isCollapsed("sm") and #DG.active == 0, "Show opens the group, expands the dungeon and closes the notice")
ok(DG.show("nothing") == nil, "Show on an unknown dungeon does nothing")

-- Once per dungeon per character
shown = DG.onLevelUp(30, opts({ prevLevel = 29 }))
ok(#shown == 0, "the same dungeon never prompts again for this character")
fresh(QUESTMEISTER_DB)
shown = DG.onLevelUp(30, opts({ prevLevel = 29 }))
ok(#shown == 0, "it stays recorded after a reload (saved variables)")
charName = "Other"
fresh(QUESTMEISTER_DB)
shown = DG.onLevelUp(30, opts({ prevLevel = 29 }))
ok(#shown == 1 and shown[1].key == "sm", "another character gets its own notice")
ok(QUESTMEISTER_DB.dungeons.noticed["Other-Realm"].sm == 30 and QUESTMEISTER_DB.dungeons.noticed["Tester-Realm"].sm == 30, "notices are stored per character")

-- Later closes the notice and it does not return
ok(DG.later("sm") == true and #DG.active == 0, "Later closes the notice")
ok(DG.later("sm") == false, "Later on a closed notice is a no-op")
shown = DG.onLevelUp(30, opts({ prevLevel = 29 }))
ok(#shown == 0 and DG.noticed("sm"), "Later: the dungeon does not return for this character")
fresh(QUESTMEISTER_DB)
shown = DG.onLevelUp(31, opts({ prevLevel = 30 }))
ok(#shown == 0, "a later level-up does not bring a dismissed dungeon back")

-- Newly in range only; nothing to pick up means no notice
charName = "Third"
fresh()
ok(#DG.onLevelUp(31, opts({ prevLevel = 30 })) == 0, "no dungeon newly enters range at 31 for this table")
fresh()
local all = DG.onLevelUp(24, opts({ prevLevel = 23, level = 24 }))
local ks = {}
for _, n in ipairs(all) do ks[#ks + 1] = n.key end
table.sort(ks)
ok(table.concat(ks, ",") == "bfd,dalaran,excav,stock", "level 24 raises the dungeons that start at 24 (" .. table.concat(ks, ",") .. ")")
fresh()
local doneAll = {}
for _, q in ipairs(DG.find("sm").quests) do doneAll[q.id] = true end
ok(#DG.onLevelUp(30, opts({ prevLevel = 29, completed = doneAll })) == 0 and not DG.noticed("sm"), "everything already picked up: no notice and nothing recorded")
fresh()
shown = DG.onLevelUp(30, opts({ prevLevel = 29, completed = { [96800] = true } }))
ok(#shown == 1 and shown[1].count == 1 and shown[1].text == "Scarlet Monastery is in range \194\183 1 quest to pick up", "one quest left reads '1 quest to pick up'")
fresh()
ok(#DG.onLevelUp(30, opts({ prevLevel = 30 })) == 0, "a dungeon already in range at the previous level raises nothing")
fresh()
shown = DG.onLevelUp(31, opts({ prevLevel = 29 }))
ok(#shown == 1 and shown[1].key == "sm", "a two-level jump still raises the dungeon that was entered on the way")
fresh()
ok(#DG.onLevelUp("junk") == 0 and #DG.onLevelUp(nil) == 0, "bad level argument raises nothing")
fresh()
ok(#DG.onLevelUp(30, opts({ prevLevel = 29, faction = "H", race = "Orc" })) == 1, "Horde at 30: its own pickups raise the dungeon")
fresh()
shown = DG.onLevelUp(15, opts({ prevLevel = 14, faction = "A", level = 15 }))
ok(#shown == 1 and shown[1].key == "wc" and not DG.noticed("rfc"), "level 15 Alliance: Wailing Caverns only; Ragefire Chasm has no Alliance pickups")

-- Combat: queued, shown after combat, once only
fresh()
seen = {}
DG.onNotice = function(n) seen[#seen + 1] = n end
shown = DG.onLevelUp(30, opts({ prevLevel = 29, inCombat = true }))
ok(#shown == 0 and #DG.pending == 1 and #seen == 0 and not DG.noticed("sm"), "in combat: no notice, nothing recorded, one queued")
shown = DG.onLevelUp(30, opts({ prevLevel = 29, inCombat = true }))
ok(#DG.pending == 1, "a repeat in combat does not queue twice")
shown = DG.handleEvent("PLAYER_REGEN_ENABLED", nil, opts({ inCombat = true }))
ok(#shown == 0 and #DG.pending == 1, "still in combat: stays queued")
shown = DG.handleEvent("PLAYER_REGEN_ENABLED", nil, opts({ inCombat = false }))
ok(#shown == 1 and shown[1].key == "sm" and #DG.pending == 0 and #seen == 1 and DG.noticed("sm"), "out of combat: the queued notice shows once")
ok(#DG.flush(opts({ inCombat = false })) == 0, "flush with nothing queued shows nothing")

-- Combat state comes from InCombatLockdown when not passed in
fresh()
local lockdown = true
InCombatLockdown = function() return lockdown end
ok(DG.inCombat() == true, "reads InCombatLockdown")
local o2 = opts({ prevLevel = 29 })
o2.inCombat = nil
shown = DG.onLevelUp(30, o2)
ok(#shown == 0 and #DG.pending == 1, "InCombatLockdown defers the notice")
lockdown = false
shown = DG.flush(o2)
ok(#shown == 1, "and releases it once combat ends")
InCombatLockdown = nil
ok(DG.inCombat() == false, "no combat API: not in combat")

-- Queued notice dropped if the player left the range or picked everything up
fresh()
DG.onLevelUp(30, opts({ prevLevel = 29, inCombat = true }))
shown = DG.flush(opts({ inCombat = false, level = 41 }))
ok(#shown == 0 and not DG.noticed("sm"), "queued notice is dropped once the player is past the range")
fresh()
DG.onLevelUp(30, opts({ prevLevel = 29, inCombat = true }))
shown = DG.flush(opts({ inCombat = false, completed = doneAll }))
ok(#shown == 0 and not DG.noticed("sm"), "queued notice is dropped when nothing is left to pick up")

-- Several dungeons at once
fresh()
shown = DG.onLevelUp(24, opts({ prevLevel = 23, level = 24 }))
ok(#shown == 4 and #DG.active == 4, "several notices stack")
DG.show("bfd")
DG.later("stock")
ok(#DG.active == 2, "each notice closes on its own")

-- Header keys and saved toggles (the panel saves header clicks through these)
fresh()
ok(DG.headerKey("sm") == "quest:dungeons:sm", "dungeon header key")
ok(DG.onHeaderToggle(DG.KEY, false) and DG.closed() == true, "closing the group header is saved")
ok(DG.onHeaderToggle(DG.KEY, true) and DG.closed() == false, "opening the group header is saved")
ok(DG.onHeaderToggle(DG.headerKey("sm"), true) and DG.isCollapsed("sm") == false, "expanding a dungeon header is saved")
ok(DG.onHeaderToggle(DG.headerKey("sm"), false) and DG.isCollapsed("sm") == true, "collapsing a dungeon header is saved")
ok(DG.onHeaderToggle("quest:zone:elwynn", true) == false and DG.onHeaderToggle(DG.headerKey("nope"), true) == false, "other headers are left alone")

-- Pruning open notices when the quests change
fresh()
shown = DG.onLevelUp(30, opts({ prevLevel = 29 }))
ok(#shown == 1 and #DG.active == 1, "a notice is open")
ok(#DG.prune(opts({ level = 30 })) == 0 and #DG.active == 1, "pruning keeps a notice that still has quests to pick up")
DG.prune(opts({ level = 30, completed = { [96800] = true } }))
ok(#DG.active == 1 and DG.active[1].count == 1 and DG.active[1].text == "Scarlet Monastery is in range \194\183 1 quest to pick up", "pruning refreshes the count")
local dropped = DG.prune(opts({ level = 30, completed = doneAll }))
ok(#dropped == 1 and dropped[1] == "sm" and #DG.active == 0, "pruning drops a notice with nothing left to pick up")
shown = DG.onLevelUp(30, opts({ prevLevel = 29 }))
ok(#shown == 0, "a dropped notice is not raised again")
fresh()
DG.onLevelUp(30, opts({ prevLevel = 29 }))
ok(#DG.prune(opts({ level = 45 })) == 1 and #DG.active == 0, "pruning drops a notice once the player is past the range")

-- Notice placement: above the tracker unless that reaches the top fifth of the screen
ok(DG.GAP == 8, "the notice sits 8 px from the tracker")
ok(DG.placement(500, 1080, 1) == "above", "placement: room above the tracker")
ok(DG.placement(1000, 1080, 1) == "below", "placement: a tracker near the top puts the notice below it")
ok(DG.placement(500, 1080, 1) == "above" and DG.placement(500, 1080, 4) == "below", "placement: a tall stack that would reach the top fifth goes below")
ok(DG.placement(nil, 1080, 1) == "free" and DG.placement(500, nil, 1) == "free", "placement: no tracker or no screen size leaves it free")

-- Events
fresh()
ok(#DG.handleEvent("PLAYER_ENTERING_WORLD", nil, opts({ level = 29 })) == 0 and DG.lastLevel == 29, "entering the world records the level")
shown = DG.handleEvent("PLAYER_LEVEL_UP", 30, opts({}))
ok(#shown == 1 and DG.lastLevel == 30, "PLAYER_LEVEL_UP uses the remembered previous level")
ok(#DG.handleEvent("SOMETHING_ELSE") == 0, "unknown events do nothing")

-- Headless safety: no game API at all
fresh()
UnitName, GetRealmName, UnitFactionGroup, UnitClass, UnitRace, UnitLevel = nil, nil, nil, nil, nil, nil
ok(DG.faction() == nil and DG.playerClass() == nil and DG.playerRace() == nil and DG.playerLevel() == nil, "player getters are nil without the API")
ok(DG.charKey() == "player-realm", "character key falls back")
ok(DG.collect({}) == nil, "no level: no group")
c = DG.collect({ level = 30, inCombat = false })
ok(c ~= nil and groupOf(c, "gnomer").total == 15, "with no faction known every row counts (" .. groupOf(c, "gnomer").total .. ")")
ok(#DG.savedInstances() == 0 and DG.lockedOut("sm") == false, "saved instances are empty without the API")

-- Game API stubs
UnitFactionGroup = function() return "Horde" end
UnitClass = function() return "Warrior", "WARRIOR" end
UnitRace = function() return "Orc", "Orc" end
UnitLevel = function() return 30 end
ok(DG.faction() == "H" and DG.playerClass() == "WARRIOR" and DG.playerRace() == "Orc" and DG.playerLevel() == 30, "player getters read the game API")
UnitFactionGroup = function() error("boom") end
ok(DG.faction() == nil, "a failing API call is contained")
UnitFactionGroup = function() return "Alliance" end
local logged, flagged = {}, {}
C_QuestLog = {
    GetLogIndexForQuestID = function(q) return logged[q] end,
    IsQuestFlaggedCompleted = function(q) return flagged[q] == true end,
}
logged[2922] = 3
flagged[2930] = true
c = DG.collect({ inCombat = false, class = "WARRIOR", race = "Human" })
ok(groupOf(c, "gnomer").picked == 2, "default state reads the quest log and completion flags")
C_QuestLog, GetQuestLogIndexByID, IsQuestFlaggedCompleted = nil, function(q) return q == 2922 and 2 or 0 end, function(q) return q == 2930 end
c = DG.collect({ inCombat = false, class = "WARRIOR", race = "Human" })
ok(groupOf(c, "gnomer").picked == 2, "older quest-log globals work too")
GetQuestLogIndexByID, IsQuestFlaggedCompleted = nil, nil

-- Saved instances (stubbed; the live call needs a game client)
local saved = { { "Scarlet Monastery", 12345, 3600 }, { "Elsewhere", 5, 0 } }
GetNumSavedInstances = function() return #saved end
GetSavedInstanceInfo = function(i) return saved[i][1], saved[i][2], saved[i][3] end
local si = DG.savedInstances()
ok(#si == 2 and si[1].key == "sm" and si[1].reset == 3600 and si[2].key == nil, "saved instances map to dungeon keys")
ok(DG.lockedOut("sm") == true and DG.lockedOut("gnomer") == false, "lockout is true only while a reset time is running")
saved[1][3] = 0
ok(DG.lockedOut("sm") == false, "an expired lockout does not count")
GetNumSavedInstances, GetSavedInstanceInfo = nil, nil

-- Wiring: the engine stays pure; DungeonPanel.lua draws it and forwards the game events; Lanes.lua calls the painter.
local function readAll(p) local f = io.open(p, "rb") local s = f:read("*a") f:close() return s end
local engine = readAll(REPO .. "/Questmeister/Dungeons.lua")
ok(not engine:find("CreateFrame", 1, true) and not engine:find("RegisterEvent", 1, true), "the engine creates no frames and registers no events")
local panelSrc = readAll(REPO .. "/Questmeister/DungeonPanel.lua")
for _, e in ipairs({ "PLAYER_LEVEL_UP", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "PLAYER_ENTERING_WORLD", "QUEST_LOG_UPDATE", "QUEST_ACCEPTED", "QUEST_TURNED_IN", "QUEST_REMOVED" }) do
    ok(panelSrc:find('"' .. e .. '"', 1, true) ~= nil, "DungeonPanel.lua listens for " .. e)
end
ok(panelSrc:find("DG.handleEvent(event, arg1)", 1, true) ~= nil, "DungeonPanel.lua forwards the level-up, combat and world events to the engine")
local lanesSrc = readAll(REPO .. "/Questmeister/Lanes.lua")
ok(lanesSrc:find("NAV.TL.paintDungeons", 1, true) ~= nil and lanesSrc:find("onHeaderToggle", 1, true) ~= nil, "Lanes.lua draws the group and saves header clicks through the engine")
local pq = lanesSrc:match("function NAV%.TL%.paintQuest%(groups%).-\nfunction ")
local posAtt, posDg, posZone = pq:find("paintAttuneHead", 1, true), pq:find("paintDungeons", 1, true), pq:find("for _, z in ipairs(zones)", 1, true)
ok(posAtt and posDg and posZone and posAtt < posDg and posDg < posZone, "paintQuest draws DUNGEONS after ATTUNEMENTS and before the zone groups")
ok(not panelSrc:find("includeDungeonQuests", 1, true) and not engine:find("includeDungeonQuests", 1, true), "the group does not read the pick-list dungeon toggle")
local toc = readAll(REPO .. "/Questmeister/Questmeister.toc")
local posData, posEngine, posAttune = toc:find("DungeonData.lua", 1, true), toc:find("Dungeons.lua", 1, true), toc:find("Attunements.lua", 1, true)
ok(posData and posEngine and posAttune and posData > posAttune and posData < posEngine, "toc loads DungeonData.lua then Dungeons.lua after Attunements.lua")

-- 4. Three-column classification (PICK UP / QUESTING / TURN IN)
fresh()
do
    -- 0 / 3 Wailing Caverns (Alliance, level 20, nothing picked up): ONLY in PICK UP
    local o20 = opts({ level = 20, faction = "A", log = {}, completed = {}, readyToTurnIn = {} })
    local lanes0 = DG.collectLanes(o20)
    ok(lanes0.pick ~= nil, "0/3 WC: Pick Up lane has dungeons")
    ok(lanes0.quest == nil, "0/3 WC: Questing lane is nil when no active incomplete dungeon quests")
    ok(lanes0.turn == nil, "0/3 WC: Turn In lane is nil when no ready-to-turn-in dungeon quests")
    local wcPick = groupOf(lanes0.pick, "wc")
    ok(wcPick ~= nil and wcPick.picked == 0 and wcPick.total == 3 and wcPick.unpicked == 3, "WC at 0/3 appears in Pick Up with 3 unpicked")
    ok(DG.pickProgressText(wcPick) == "0 / 3", "WC at 0/3 shows '0 / 3' count: " .. tostring(DG.pickProgressText(wcPick)))
    ok(DG.collapsedSummary(wcPick) == "Inside Wailing Caverns" .. DG.DOT .. "2 quests ready", "WC keeps giver subline: " .. tostring(DG.collapsedSummary(wcPick)))

    -- Partial Deadmines (5 of 6 picked up: 1 unpicked [92753], 3 active incomplete [166,167,168], 2 ready to turn in [214,2040])
    local oPartial = opts({
        level = 20, faction = "A",
        log = { [166] = true, [167] = true, [168] = true, [214] = true, [2040] = true },
        completed = { [155] = true, [2041] = true, [92752] = true },
        readyToTurnIn = { [214] = true, [2040] = true },
    })
    local lp = DG.collectLanes(oPartial)
    local dmP = groupOf(lp.pick, "dm")
    local dmQ = groupOf(lp.quest, "dm")
    local dmT = groupOf(lp.turn, "dm")
    ok(dmP ~= nil and #dmP.pickRows == 1 and dmP.pickRows[1].qid == 92753, "partial DM: Pick Up has only the 1 unpicked quest (92753)")
    ok(DG.pickProgressText(dmP) == "1 left", "partial DM: Pick Up compact count is '1 left': " .. tostring(DG.pickProgressText(dmP)))
    ok(dmQ ~= nil and #dmQ.questRows == 3 and dmQ.activeIncomplete == 3, "partial DM: Questing has only the 3 active incomplete quests")
    ok(DG.progressText(dmQ) == "5 / 6", "partial DM: Questing keeps 5 / 6 progress text")
    ok(dmT ~= nil and #dmT.turnRows == 2 and dmT.readyToTurnIn == 2, "partial DM: Turn In has only the 2 ready-to-turn-in quests")
    ok(DG.turnProgressText(dmT) == "2 ready", "partial DM: Turn In pill reads '2 ready'")
    -- Zero duplicate quest IDs across columns for Deadmines
    local seenCols = {}
    local dupes = 0
    for _, r in ipairs(dmP.pickRows) do if seenCols[r.qid] then dupes = dupes + 1 end seenCols[r.qid] = "pick" end
    for _, r in ipairs(dmQ.questRows) do if seenCols[r.qid] then dupes = dupes + 1 end seenCols[r.qid] = "quest" end
    for _, r in ipairs(dmT.turnRows) do if seenCols[r.qid] then dupes = dupes + 1 end seenCols[r.qid] = "turn" end
    ok(dupes == 0 and seenCols[92753] == "pick" and seenCols[166] == "quest" and seenCols[167] == "quest" and seenCols[168] == "quest" and seenCols[214] == "turn" and seenCols[2040] == "turn", "partial DM: every quest belongs to exactly one column with zero duplicates")
    -- Wailing Caverns (still 0/3) lives ONLY in Pick Up, never Questing or Turn In
    ok(groupOf(lp.pick, "wc") ~= nil and groupOf(lp.quest, "wc") == nil and groupOf(lp.turn, "wc") == nil, "0/3 WC stays only in Pick Up while partial DM splits across all 3 columns")

    -- All picked-up quests complete (unpicked == 0, activeIncomplete == 0, readyToTurnIn == 6): leaves Questing & Pick Up, ONLY in Turn In
    local oAllReady = opts({
        level = 20, faction = "A",
        log = { [166] = true, [167] = true, [168] = true, [214] = true, [2040] = true, [92753] = true },
        completed = {},
        readyToTurnIn = { [166] = true, [167] = true, [168] = true, [214] = true, [2040] = true, [92753] = true },
    })
    local lDone = DG.collectLanes(oAllReady)
    ok(groupOf(lDone.pick, "dm") == nil, "all-ready DM leaves Pick Up")
    ok(lDone.quest == nil, "all-ready DM leaves Questing (Questing lane nil)")
    local dmOnlyT = groupOf(lDone.turn, "dm")
    ok(dmOnlyT ~= nil and #dmOnlyT.turnRows == 6, "all-ready DM appears ONLY in Turn In with all 6 quests")

    -- Per-lane header keys and collapse persistence
    ok(DG.laneKey("pick") == "pick:dungeons" and DG.laneKey("quest") == "quest:dungeons" and DG.laneKey("turn") == "turn:dungeons", "per-lane group header keys")
    ok(DG.headerKey("dm", "pick") == "pick:dungeons:dm" and DG.headerKey("dm", "turn") == "turn:dungeons:dm", "per-lane dungeon sub-header keys")
    ok(DG.onHeaderToggle("pick:dungeons", false) and DG.closed("pick") and not DG.closed("quest") and not DG.closed("turn"), "closing Pick Up DUNGEONS does not close Questing or Turn In")
    ok(DG.onHeaderToggle("turn:dungeons:dm", true) and not DG.isCollapsed("dm", "turn") and DG.isCollapsed("dm", "pick"), "expanding a dungeon in Turn In is saved independently of Pick Up")
    DG.setClosed(false)
    ok(not DG.closed("pick") and not DG.closed("quest") and not DG.closed("turn"), "DG.setClosed(false) opens all lanes")
    -- Triad accent colors in headerTitle
    ok(DG.headerTitle(dmP, true, "pick"):find("|cff56B4FF", 1, true) ~= nil, "Pick Up headerTitle tints range #56B4FF")
    ok(DG.headerTitle(dmQ, true, "quest"):find("|cffA58BFF", 1, true) ~= nil, "Questing headerTitle tints range #A58BFF")
    ok(DG.headerTitle(dmT, true, "turn"):find("|cff47D18C", 1, true) ~= nil, "Turn In headerTitle tints range #47D18C")
end

io.write(string.format("%d passed, %d failed\n", passed, failed))
if failed > 0 then os.exit(1) end
