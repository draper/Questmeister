-- Item-started / mob-drop quests stay in the quest database, but Pick Up hides them until
-- the starter item is in the bags. Quest 96138 Merrick's Bow is the live Duskwood case.
-- Usage: lua5.1 tools/test_item_starts.lua <repo>

local REPO = arg[1] or "."
local passed, failed = 0, 0
local function ok(cond, name)
    if cond then passed = passed + 1; io.write("PASS ", name, "\n")
    else failed = failed + 1; io.write("FAIL ", name, "\n") end
end

local load = dofile(REPO .. "/tools/layers_load.lua")
local QM = load(REPO)
QM.public = function(v) return v end
QM.pcallVal = function(fn, ...)
    if type(fn) ~= "function" then return nil end
    local o, a, b = pcall(fn, ...)
    if o then return a, b end
end
QM.asNumber = function(v) return tonumber(v) end
QM.playerLevelNow = function() return 30 end
QM.db = function() return { settings = {} } end
local frames = {}
CreateFrame = function()
    local f = { events = {}, scripts = {} }
    f.RegisterEvent = function(self, event) self.events[event] = true end
    f.SetScript = function(self, name, fn) self.scripts[name] = fn end
    f.Hide = function() end
    f.Show = function() end
    frames[#frames + 1] = f
    return f
end

local bagCounts = {}
GetItemCount = function(itemId)
    return bagCounts[itemId] or 0
end

local refreshed = 0
Questmeister = Questmeister or {}
Questmeister.RefreshQuestLog = function()
    refreshed = refreshed + 1
end

local zfChunk = assert(loadfile(REPO .. "/Questmeister/ZoneFeed.lua"))
zfChunk("Questmeister", QM)

local Own, Rules, ZF = QM.Data.Own, QM.Logic.Rules, QM.ZF
local Starts = QM.Data.ItemStarts

ok(type(Starts) == "table" and Starts[96138] == 281142, "ItemStarts records Merrick's Bow 96138 starter item 281142")

local f = Own.Facts(96138)
ok(f ~= nil, "quest 96138 stays in the compiled quest database")
ok(f and f.name == "Merrick's Bow", "quest 96138 keeps its name")
ok(f and f.itemStarted == true, "quest 96138 is marked item-started")
ok(f and f.sourceItemId == 281142, "quest 96138 exposes starter item 281142")
ok(f and f.turnIn and f.turnIn.uiMapId == 1431, "quest 96138 still has its Darkshire turn-in")
ok(f and f.available == "yes", "quest 96138 remains available in the database")

local f883 = Own.Facts(883)
ok(f883 and f883.itemStarted and f883.sourceItemId == 5099, "Lakota'mani 883 records Hoof of Lakota'mani 5099")

local f56 = Own.Facts(56)
ok(f56 and not f56.itemStarted and f56.giver and f56.giver.actor, "The Night Watch 56 stays a normal NPC pickup")

local f225 = Own.Facts(225)
ok(f225 and not f225.itemStarted, "The Weathered Grave 225 stays an object pickup, not item-started")

local function ctx(bags)
    return {
        level = 30, gray = ZF.zoneFeedGrayLevel(30), inLog = {}, completed = {},
        haveCompletedList = true, faction = "A", race = "Human", class = "WARRIOR",
        bags = bags,
    }
end

local entry96138 = { id = 96138, req = 18, lvl = 28, available = "yes" }
bagCounts = {}
local hidden, whyHidden = ZF.zoneFeedEligible(entry96138, ctx({}))
ok(hidden == false and whyHidden == "item-started",
    "Pick Up hides 96138 when Merrick's Bow is not in the bags (" .. tostring(whyHidden) .. ")")

local shown = ZF.zoneFeedEligible(entry96138, ctx({ [281142] = 1 }))
ok(shown == true, "Pick Up lists 96138 once Merrick's Bow is in the bags")

bagCounts = { [281142] = 1 }
local shownLive = ZF.zoneFeedEligible(entry96138, {
    level = 30, gray = ZF.zoneFeedGrayLevel(30), inLog = {}, completed = {},
    haveCompletedList = true, faction = "A", race = "Human", class = "WARRIOR",
})
ok(shownLive == true, "Pick Up reads GetItemCount for starter item 281142")

local entry56 = { id = 56, req = f56.requiredLevel, lvl = f56.level, available = f56.available }
local ctx56 = ctx({})
ctx56.level = 28
ctx56.gray = ZF.zoneFeedGrayLevel(28)
ok(ZF.zoneFeedEligible(entry56, ctx56) == true, "normal NPC quest 56 still appears in Pick Up with empty bags")

local entry225 = { id = 225, req = f225.requiredLevel, lvl = f225.level, available = f225.available }
-- Weathered Grave is level 35, red at player 30; eligibility here only checks the item-start gate
-- by confirming the hide reason is not item-started.
local ok225, why225 = ZF.zoneFeedEligible(entry225, ctx({}))
ok(why225 ~= "item-started", "object-started 225 is not hidden as item-started (" .. tostring(why225) .. ")")

local rulesEmpty = { level = 30, completed = {}, inLog = {}, hidden = {}, bags = {} }
local okR, ruleR = Rules.Check(f, rulesEmpty, Rules.defaults)
ok(okR == false and ruleR == "item", "Rules leave 96138 out until the starter item is in the bags")
local okR2 = Rules.Check(f, { level = 30, completed = {}, inLog = {}, hidden = {}, bags = { [281142] = 1 } }, Rules.defaults)
ok(okR2 == true, "Rules keep 96138 once item 281142 is in the bags")
local okR3 = Rules.Check(f, { level = 30, completed = {}, inLog = { [96138] = true }, hidden = {}, bags = {} }, Rules.defaults)
ok(okR3 == true, "Rules keep 96138 after it is accepted into the quest log")

local f830 = Own.Facts(830)
ok(f830 and f830.itemStarted and f830.sourceItemId == nil, "Admiral's Orders 830 is item-started with no recorded starter item ID")
local hide830, why830 = ZF.zoneFeedEligible({ id = 830, req = f830.requiredLevel, lvl = f830.level, available = f830.available },
    { level = 20, gray = 0, inLog = {}, completed = {}, haveCompletedList = true, faction = "H", race = "Orc", class = "WARRIOR", bags = {} })
ok(hide830 == false and why830 == "item-started", "item-started quests with no starter item ID stay out of Pick Up")

local leakHidden = 0
for qid, itemId in pairs(Starts) do
    local facts = Own.Facts(qid)
    if facts and facts.itemStarted then
        local bags = {}
        local okHide, why = ZF.zoneFeedEligible({
            id = qid, req = facts.requiredLevel, lvl = facts.level, available = facts.available,
        }, {
            level = math.max(facts.requiredLevel or 1, facts.level or 1),
            gray = 0, inLog = {}, completed = {}, haveCompletedList = true,
            faction = facts.faction, race = facts.races and facts.races[1], class = facts.classes and facts.classes[1],
            bags = bags,
        })
        if okHide == false and why == "item-started" then leakHidden = leakHidden + 1 end
        if itemId and itemId > 0 then
            bags[itemId] = 1
        end
    end
end
ok(leakHidden >= 90, "recorded item-started quests are hidden from Pick Up with empty bags (" .. leakHidden .. ")")

local zfFrame
for _, frame in ipairs(frames) do
    if frame.events.BAG_UPDATE_DELAYED and frame.scripts.OnEvent then
        zfFrame = frame
        break
    end
end
ok(zfFrame ~= nil, "Zone Feed listens for BAG_UPDATE_DELAYED")
ok(zfFrame and not zfFrame.events.BAG_UPDATE, "Zone Feed does not refresh on every BAG_UPDATE")

local function fireBagDelayed()
    zfFrame.scripts.OnEvent(zfFrame, "BAG_UPDATE_DELAYED")
end

bagCounts = {}
ZF.heldStarterSig = ZF.starterItemSignature()
ZF.zoneFeedCache.signature = "cached"
refreshed = 0
fireBagDelayed()
ok(refreshed == 0 and ZF.zoneFeedCache.signature == "cached",
    "an ordinary bag update with no starter-item change does not refresh Pick Up")

bagCounts = { [281142] = 1 }
fireBagDelayed()
ok(refreshed == 1 and ZF.zoneFeedCache.signature == nil,
    "looting Merrick's Bow refreshes the open Pick Up panel")
ok(ZF.zoneFeedEligible(entry96138, {
    level = 30, gray = ZF.zoneFeedGrayLevel(30), inLog = {}, completed = {},
    haveCompletedList = true, faction = "A", race = "Human", class = "WARRIOR",
}) == true, "after the bag refresh, 96138 is eligible for Pick Up")

ZF.zoneFeedCache.signature = "cached-again"
fireBagDelayed()
ok(refreshed == 1 and ZF.zoneFeedCache.signature == "cached-again",
    "a second bag update with the same starter item does not refresh again")

bagCounts = {}
fireBagDelayed()
ok(refreshed == 2 and ZF.zoneFeedCache.signature == nil,
    "losing the starter item refreshes Pick Up so 96138 can hide again")

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
