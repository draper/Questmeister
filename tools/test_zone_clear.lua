-- Smart zone clear engine: verdicts, reasons, irreversible warnings, combat lock and the
-- one-abandon-per-click countdown.
-- Usage: lua5.1 tools/test_zone_clear.lua <repo>
local REPO = arg[1] or "."
local passed, failed = 0, 0
local function ok(c, m)
    if c then passed = passed + 1 io.write("PASS ", m, "\n")
    else failed = failed + 1 io.write("FAIL ", m, "\n") end
end

UnitFactionGroup = function() return "Alliance" end
local before = {}
for k in pairs(_G) do before[k] = true end

local load = dofile(REPO .. "/tools/layers_load.lua")
local QM = load(REPO)
for _, file in ipairs({ "Attunements.lua", "ZoneClear.lua" }) do
    local chunk, err = loadfile(REPO .. "/Questmeister/" .. file)
    assert(chunk, err)
    chunk("Questmeister", QM)
end
local ZC = QM.ZoneClear
ok(type(ZC) == "table" and type(ZC.classify) == "function" and type(ZC.newSession) == "function", "module loads and exposes classify and newSession")

local leaks = {}
for k in pairs(_G) do
    if not before[k] and k ~= "QM_ATTUNEMENTS" then leaks[#leaks + 1] = k end
end
ok(#leaks == 0, "no global leaks (" .. table.concat(leaks, ",") .. ")")

local function has(item, tag) return item.tags[tag] == true end
local function reasonTags(item)
    local t = {}
    for _, r in ipairs(item.reasons) do t[#t + 1] = r.tag end
    table.sort(t)
    return table.concat(t, ",")
end

-- A plain player on Loch Modan (map 1432) with no compiled data: tests feed facts and chains.
local function player(extra)
    local ctx = {
        level = 30, faction = "Alliance", uiMapId = 1432, zone = "Loch Modan", xpMax = 40000,
        facts = function() return nil end, downstream = function() return {} end,
    }
    for k, v in pairs(extra or {}) do ctx[k] = v end
    return ctx
end
local function quest(id, extra)
    local q = { questID = id, title = "Quest " .. id, level = 30, zone = "Loch Modan" }
    for k, v in pairs(extra or {}) do q[k] = v end
    return q
end

-- ===== Keep =====
local it = ZC.classify(quest(900001, { isComplete = true }), player())
ok(it.verdict == "Keep" and has(it, "nearly_done") and it.reasonText:find("Ready to turn in", 1, true), "complete quest: Keep, nearly_done, 'Ready to turn in'")
ok(it.checked == false and not it.irreversible and it.warning == nil, "Keep starts unchecked, no warning")

it = ZC.classify(quest(900002, { objectives = { { have = 8, need = 10 } } }), player())
ok(it.verdict == "Keep" and has(it, "nearly_done") and it.reasonText:find("80%%"), "8 of 10 objectives: Keep, nearly done at 80%")
it = ZC.classify(quest(900003, { objectives = { { have = 3, need = 10 }, { have = 1, need = 1 } } }), player())
ok(not has(it, "nearly_done"), "4 of 11 objectives is not nearly done")
it = ZC.classify(quest(900004, { objectives = { { finished = true }, { have = 5, need = 5 } } }), player())
ok(has(it, "nearly_done") and it.reasonText:find("Ready to turn in", 1, true) ~= nil, "objectives with finished flags count as done")

it = ZC.classify(quest(900005), player({ downstream = function(q) return q == 900005 and { 900006, 900007 } or {} end }))
ok(it.verdict == "Keep" and has(it, "chain") and it.reasonText:find("unlocks 2 more quests", 1, true), "prerequisite of 2 later quests: Keep, chain")
it = ZC.classify(quest(900005, { level = 10 }), player({ downstream = function() return { 900006 } end }))
ok(it.verdict == "Keep" and has(it, "chain") and has(it, "grey"), "a chain step stays Keep even when grey")
ok(it.reasonText:find("unlocks 1 more quest in", 1, true) ~= nil, "singular wording for one later quest")

it = ZC.classify(quest(900008, { reward = { upgrade = "Sturdy Cloak", items = {}, choices = { { name = "Sturdy Cloak", upgrade = true } }, copper = 100 } }), player())
ok(it.verdict == "Keep" and has(it, "reward_upgrade") and it.reasonText:find("Sturdy Cloak", 1, true), "gear upgrade reward: Keep, reward_upgrade names the item")
it = ZC.classify(quest(900009, { reward = { choices = { { name = "Axe", upgrade = true }, { name = "Mace", upgrade = false } }, copper = 0 } }), player())
ok(has(it, "reward_upgrade") and it.verdict == "Keep", "an upgrade among the choices counts")
it = ZC.classify(quest(900010, { reward = { choices = { { name = "Axe", upgrade = false } }, copper = 0 } }), player())
ok(not has(it, "reward_upgrade"), "no upgrade among the choices: no reward_upgrade")

it = ZC.classify(quest(900011, { reward = { copper = 12000, items = {} } }), player())
ok(it.verdict == "Keep" and has(it, "gold_value") and it.reasonText:find("1g 20s", 1, true), "1g 20s at level 30: Keep, gold_value")
it = ZC.classify(quest(900012, { reward = { copper = 100, choices = { { name = "Junk", sellValue = 20000 } } } }), player())
ok(has(it, "gold_value"), "best item sell value counts toward gold value")

-- ===== Drop =====
it = ZC.classify(quest(900020, { level = 15 }), player())
ok(it.verdict == "Drop" and has(it, "grey") and it.checked == true, "grey quest: Drop, starts checked")
ok(it.reasonText:find("level 15", 1, true) ~= nil and it.reasonText:find("level 30", 1, true) ~= nil, "grey reason names both levels")
it = ZC.classify(quest(900021, { level = 25 }), player())
ok(not has(it, "grey"), "level 25 is not grey for a level 30 player (default gap 6)")
it = ZC.classify(quest(900021, { level = 24 }), player())
ok(has(it, "grey"), "level 24 is grey for a level 30 player")
it = ZC.classify(quest(900021, { level = 25 }), player({ greyGap = 5 }))
ok(has(it, "grey"), "the client green range (ctx.greyGap = 5) overrides the default gap")
ok(ZC.greyGap(10) == 5 and ZC.greyGap(30) == 6 and ZC.greyGap(60) == 8, "default grey gap grows with level (5, 6, 8)")

it = ZC.classify(quest(900022, { xp = 100 }), player())
ok(has(it, "low_xp") and not has(it, "grey"), "100 XP on a 40000 bar is low XP")
ok(it.verdict == "Your call", "low XP alone is not enough to drop: Your call")
it = ZC.classify(quest(900022, { xp = 2000 }), player())
ok(not has(it, "low_xp"), "2000 XP on a 40000 bar is fine")
it = ZC.classify(quest(900022, { xp = 400 }), player({ xpMax = false }))
ok(has(it, "low_xp"), "no level bar: 400 XP at level 30 is under 25 per level")
it = ZC.classify(quest(900022), player({ facts = function() return { xp = 90, level = 30 } end }))
ok(has(it, "low_xp"), "XP falls back to the compiled facts")

it = ZC.classify(quest(900023, { xp = 100, reward = { copper = 10, items = {}, choices = {} } }), player())
ok(has(it, "poor_reward") and has(it, "low_xp") and it.verdict == "Drop" and it.checked, "low XP plus poor reward: Drop, checked")
it = ZC.classify(quest(900023, { reward = { copper = 10 } }), player())
ok(has(it, "poor_reward") and it.verdict == "Your call", "poor reward alone: Your call")
it = ZC.classify(quest(900023), player())
ok(not has(it, "poor_reward"), "unknown rewards never count as poor")

local farFacts = function() return { level = 30, xp = 100, turnIn = { uiMapId = 1411, x = 0.5, y = 0.5 }, objectives = {} } end
it = ZC.classify(quest(900024), player({ facts = farFacts }))
ok(has(it, "far") and it.reasonText:find("another zone", 1, true), "turn-in on a different map: far")
ok(it.verdict == "Drop", "far plus low XP (from facts): Drop")
it = ZC.classify(quest(900024), player({ facts = function() return { level = 30, turnIn = { uiMapId = 1411 } } end }))
ok(it.verdict == "Your call" and has(it, "far"), "far alone: Your call")
it = ZC.classify(quest(900024), player({ facts = farFacts, sameZone = function(a, b) return a == 1411 and b == 1432 end }))
ok(not has(it, "far"), "ctx.sameZone can say two maps are one zone")
it = ZC.classify(quest(900025), player({
    facts = function() return { level = 30, turnIn = { uiMapId = 1432, x = 0.9, y = 0.9 } } end,
    pos = { uiMapId = 1432, x = 0.1, y = 0.1 } }))
ok(has(it, "far") and it.reasonText:find("across the zone", 1, true), "same map but across it: far")
it = ZC.classify(quest(900025), player({
    facts = function() return { level = 30, turnIn = { uiMapId = 1432, x = 0.2, y = 0.2 } } end,
    pos = { uiMapId = 1432, x = 0.1, y = 0.1 } }))
ok(not has(it, "far"), "same map and close by: not far")
it = ZC.classify(quest(900026, { zone = "Westfall" }), player())
ok(has(it, "far") and it.reasonText:find("Westfall", 1, true), "no map data: the zone name decides (Westfall vs Loch Modan)")
it = ZC.classify(quest(900026, { zone = "loch modan" }), player())
ok(not has(it, "far"), "zone names compare without case")
it = ZC.classify(quest(900027), player({ uiMapId = false, zone = false }))
ok(not has(it, "far"), "no location facts at all: far is unknown, not set")

-- ===== Your call =====
it = ZC.classify(quest(900030, { isComplete = true, zone = "Westfall" }), player())
ok(it.verdict == "Your call" and has(it, "nearly_done") and has(it, "far"), "ready to turn in but far: mixed signals, Your call")
ok(it.reasonText:find("Mixed signals", 1, true) ~= nil and it.checked == false, "mixed quest says why and starts unchecked")
it = ZC.classify(quest(900031, { reward = { copper = 20000 }, level = 10 }), player())
ok(it.verdict == "Your call" and has(it, "gold_value") and has(it, "grey"), "grey quest with a big payout: Your call")
it = ZC.classify(quest(900032), player())
ok(it.verdict == "Your call" and it.checked == false and #it.reasons == 1, "no signals at all: Your call with one explanation")
ok(it.reasons[1].tag == "mixed" and it.reasonText:find("No strong reason", 1, true), "no-signal reason is plain English")

-- ===== Irreversible =====
local flagged = {
    { "irreversible flag", { irreversible = true } },
    { "item-started", { startedByItem = true } },
    { "one-time", { oneTime = true } },
    { "event", { isEvent = true } },
}
for _, c in ipairs(flagged) do
    it = ZC.classify(quest(900040, { level = 5, zone = "Westfall", irreversible = c[2].irreversible, startedByItem = c[2].startedByItem, oneTime = c[2].oneTime, isEvent = c[2].isEvent }), player())
    ok(it.verdict == "Your call" and has(it, "grey") and it.irreversible and it.checked == false and type(it.warning) == "string" and #it.warning > 10,
        c[1] .. ": grey and far, shown as Your call, warns and starts unchecked")
end
it = ZC.classify(quest(900041, { level = 5 }), player({ irreversible = { [900041] = true } }))
ok(it.irreversible and it.checked == false, "ctx.irreversible set marks a quest")
it = ZC.classify(quest(900041, { level = 5 }), player({ irreversible = function(q) return q == 900041 end }))
ok(it.irreversible and it.checked == false, "ctx.irreversible function marks a quest")
it = ZC.classify(quest(900042, { level = 5 }), player({ facts = function() return { questId = 900042, level = 5, giver = nil } end }))
ok(it.irreversible and it.warning:find("item or object", 1, true), "compiled facts with no quest giver warn (started by an item or object)")
it = ZC.classify(quest(900042, { level = 5 }), player({ facts = function() return { questId = 900042, level = 5, giver = { actor = "npc:1" } } end }))
ok(not it.irreversible and it.checked == true, "a quest with a giver is not flagged irreversible")

-- Short lines for the review panel.
it = ZC.classify(quest(900060, { level = 10, objectives = { { have = 0, need = 1 } } }), player())
ok(it.shortText == "Gray level · 0/1 progress", "short text: 'Gray level · 0/1 progress' (" .. it.shortText .. ")")
ok(it.line == it.shortText, "a normal quest's row line is its short text")
it = ZC.classify(quest(900061, { isComplete = true, xp = 2450 }), player())
ok(it.shortText == "Ready to turn in · +2,450 XP", "ready to turn in shows its XP (" .. it.shortText .. ")")
it = ZC.classify(quest(900062, { startedByItem = true, level = 25 }), player())
ok(it.line:find("^Started by an item · cannot re%-accept") and it.warningShort == "Started by an item · cannot re-accept", "irreversible row line leads with the warning (" .. it.line .. ")")
ok(ZC.classify(quest(900063, { irreversible = true, level = 30 }), player()).verdict == "Your call", "irreversible with no other signal stays Your call")

-- ===== Real compiled attunements =====
local rctx = { level = 55, faction = "Alliance", xpMax = 100000, uiMapId = nil, zone = nil, completed = {}, log = {} }
it = ZC.classify(quest(4184, { level = 55, zone = "Burning Steppes" }), rctx)
ok(it.verdict == "Keep" and has(it, "attunement") and it.reasonText:find("Attunement step 3 for Onyxia", 1, true), "real table: 4184 is Onyxia step 3 for an Alliance player")
ok(it.irreversible and it.checked == false and it.warning:find("Onyxia", 1, true), "attunement quest warns and starts unchecked")
it = ZC.classify(quest(4184, { level = 5, zone = "Elsewhere" }), { level = 60, faction = "Alliance" })
ok(it.verdict == "Keep" and it.checked == false, "grey and far attunement step is still Keep and unchecked")
UnitFactionGroup = function() return "Horde" end
it = ZC.classify(quest(4184, { level = 55 }), { level = 55, faction = "Horde" })
ok(not has(it, "attunement") and not it.irreversible, "Alliance step 3 is not an attunement or irreversible for a Horde player")
it = ZC.classify(quest(4941, { level = 55 }), { level = 55, faction = "Horde" })
ok(has(it, "attunement") and it.reasonText:find("Attunement step 3 for Onyxia", 1, true), "Horde Onyxia step 3 (4941) is an attunement for a Horde player")
UnitFactionGroup = function() return "Alliance" end
it = ZC.classify(quest(5097, { level = 55 }), rctx)
ok(has(it, "attunement") and it.verdict == "Keep" and it.irreversible and it.reasonText:find("Attunement quest for Scholomance", 1, true), "optional step 0 (5097) is Keep, warned, with plain wording")
it = ZC.classify(quest(7848, { level = 55 }), rctx)
ok(not has(it, "attunement"), "unverified rows (7848) are not attunements")
ok(QM.Attune.isStep(4184) and not QM.Attune.isStep(5097), "Attune.isStep: step 3 yes, step 0 no")

-- ===== Real compiled prerequisite chains =====
local low = { level = 3, faction = "Alliance", xpMax = 400, completed = {}, log = {} }
local down = ZC.downstream(15, low)
ok(#down == 1 and down[1] == 21, "real chain: 15 (Investigate Echo Ridge) leads to 21 for a level 3 player")
down = ZC.downstream(21, low)
local has54 = false
for _, q in ipairs(down) do if q == 54 then has54 = true end end
ok(has54, "real chain: 21 leads on to 54")
it = ZC.classify(quest(15, { level = 3 }), low)
ok(it.verdict == "Keep" and has(it, "chain"), "real chain: quest 15 is Keep (chain)")
down = ZC.downstream(15, { level = 3, faction = "Alliance", completed = { [21] = true } })
ok(#down == 0, "a later quest already done does not count")
down = ZC.downstream(15, { level = 3, faction = "Alliance", log = { [21] = true } })
ok(#down == 0, "a later quest already in the log does not count")
down = ZC.downstream(15, { level = 3, faction = "Horde" })
ok(#down == 0, "a later quest for the other faction does not count")
down = ZC.downstream(15, { level = 30, faction = "Alliance" })
ok(#down == 0, "a later quest that is grey for the player does not count")
down = ZC.downstream(15, { level = 3, faction = "Alliance", completed = function(q) return q == 21 end })
ok(#down == 0, "completed may be a function")
it = ZC.classify(quest(15, { level = 3 }), { level = 30, faction = "Alliance", xpMax = 40000 })
ok(not has(it, "chain") and has(it, "grey"), "quest 15 at level 30: no chain left, grey")

-- ===== Zone classification and order =====
local items = ZC.classifyZone({
    quest(900050, { title = "B keep", isComplete = true }),
    quest(900051, { title = "A drop", level = 10 }),
    quest(900052, { title = "C call" }),
    quest(900051, { title = "duplicate" }),
    quest(900053, { title = "D drop", level = 12 }),
}, player())
ok(#items == 4, "duplicate quest IDs are listed once")
ok(items[1].verdict == "Drop" and items[2].verdict == "Drop" and items[3].verdict == "Your call" and items[4].verdict == "Keep",
    "order: Drop, then Your call, then Keep")
ok(items[1].title == "A drop" and items[2].title == "D drop", "within a verdict: level, then title")
local c = ZC.counts(items)
ok(c.Keep == 1 and c.Drop == 2 and c["Your call"] == 1, "counts per verdict")
ok(#ZC.classifyZone({}, player()) == 0 and #ZC.classifyZone(nil, player()) == 0, "empty zone gives an empty list")
ok(ZC.money(0) == "0c" and ZC.money(10000) == "1g" and ZC.money(10305) == "1g 3s 5c", "money text")
it = ZC.classify({}, nil)
ok(it.verdict == "Your call" and it.checked == false, "an empty row and no context does not error")

-- ===== Review session: selection =====
local function sessionItems()
    return ZC.newSession("Loch Modan", {
        quest(1001, { title = "Grey one", level = 10 }),
        quest(1002, { title = "Grey two", level = 11 }),
        quest(1003, { title = "Grey three", level = 12 }),
        quest(1004, { title = "Ready", isComplete = true }),
        quest(1005, { title = "Middling" }),
    }, player({ inLog = nil }))
end
local s = sessionItems()
ok(s.zone == "Loch Modan" and #s.items == 5, "session keeps the zone name and every quest")
ok(s:selectedCount() == 3 and s:buttonLabel() == "Abandon 3 quests", "starts with the three Drop quests checked: 'Abandon 3 quests'")
ok(s:isChecked(1001) and not s:isChecked(1004) and not s:isChecked(1005), "Drop checked; Keep and Your call unchecked")
local nowChecked = s:toggle(1004)
ok(nowChecked == true and s:selectedCount() == 4, "toggle checks a Keep quest")
ok(s:toggle(1004) == false and s:selectedCount() == 3, "toggle again unchecks it")
ok(s:toggle(1001) == false and s:selectedCount() == 2 and s:buttonLabel() == "Abandon 2 quests", "unchecking a Drop quest lowers the count")
ok(s:toggle(99999) == false and s:selectedCount() == 2, "an unknown quest ID changes nothing")
s:setChecked(1001, true)
ok(s:selectedCount() == 3, "setChecked(true) checks it again")
local ids = s:selectedIds()
ok(#ids == 3 and ids[1] == 1001 and ids[2] == 1002 and ids[3] == 1003, "selectedIds follow the list order")
s:setChecked(1001, false) s:setChecked(1002, false) s:setChecked(1003, false)
ok(s:selectedCount() == 0 and s:buttonLabel() == "Abandon 0 quests", "nothing selected: 'Abandon 0 quests'")
local can, why = s:canAbandon(false)
ok(can == false and why == "Nothing selected", "empty selection disables the button")
s:setChecked(1005, true)
ok(s:selectedCount() == 1 and s:buttonLabel() == "Abandon 1 quest", "one selected: 'Abandon 1 quest' (singular)")
ok(select(1, s:canAbandon(false)) == true, "one selected and out of combat: enabled")

-- irreversible toggles
local si = ZC.newSession("Westfall", {
    quest(2001, { title = "Old trinket", level = 5, zone = "Westfall", startedByItem = true }),
    quest(2002, { title = "Plain grey", level = 5, zone = "Westfall" }),
}, player())
ok(si:selectedCount() == 1 and si:isChecked(2002) and not si:isChecked(2001), "irreversible Drop quest starts unchecked; the plain one is checked")
local chk, warn = si:toggle(2001)
ok(chk == true and type(warn) == "string", "checking an irreversible quest returns its warning")
ok(si:irreversibleSelected() == 1, "irreversibleSelected counts it so the list can warn before the click")
chk, warn = si:toggle(2002)
ok(chk == false and warn == nil, "a normal quest returns no warning")

-- ===== Combat lock =====
s = sessionItems()
can, why = s:canAbandon(true)
ok(can == false and why == "In combat", "inCombat = true blocks abandon with reason 'In combat'")
local calls = 0
local res = s:stepAbandon(true, function() calls = calls + 1 return true end)
ok(res.ok == false and res.reason == "In combat" and calls == 0 and s:selectedCount() == 3, "stepAbandon in combat abandons nothing and calls nothing")
ok(res.remaining == 3 and res.label == "Abandon 3 quests" and res.finished == false, "the result keeps the label and count while blocked")
InCombatLockdown = function() return true end
can, why = s:canAbandon(false)
ok(can == false and why == "In combat", "InCombatLockdown() true blocks even when the caller says false")
can, why = s:canAbandon(nil)
ok(can == false and why == "In combat", "InCombatLockdown() true blocks when the caller passes nothing")
res = s:stepAbandon(false, function() calls = calls + 1 return true end)
ok(res.ok == false and calls == 0, "stepAbandon obeys InCombatLockdown()")
InCombatLockdown = function() return false end
ok(select(1, s:canAbandon(false)) == true, "out of combat again: enabled")
InCombatLockdown = function() error("taint") end
ok(select(1, s:canAbandon(false)) == true, "a failing InCombatLockdown does not block (guarded)")
InCombatLockdown = nil

-- ===== Countdown: one abandon per click =====
s = sessionItems()
local log = {}
local function fn(qid) log[#log + 1] = qid return true end
ok(s:buttonLabel() == "Abandon 3 quests", "countdown starts at 'Abandon 3 quests'")
res = s:stepAbandon(false, fn)
ok(res.ok and res.qid == 1001 and #log == 1, "click 1 abandons exactly one quest (1001)")
ok(res.remaining == 2 and res.label == "Abandon 2 quests" and s:buttonLabel() == "Abandon 2 quests" and not res.finished, "label counts down to 'Abandon 2 quests'")
ok(not s:isChecked(1001) and s:get(1001).abandoned, "the abandoned quest leaves the selection")
res = s:stepAbandon(false, fn)
ok(res.ok and res.qid == 1002 and #log == 2 and res.label == "Abandon 1 quest", "click 2 abandons one more and shows 'Abandon 1 quest'")
res = s:stepAbandon(false, fn)
ok(res.ok and res.qid == 1003 and #log == 3 and res.finished and res.remaining == 0, "click 3 abandons the last one and finishes")
ok(s:buttonLabel() == "Abandon 0 quests" and select(1, s:canAbandon(false)) == false, "afterwards the button is disabled")
res = s:stepAbandon(false, fn)
ok(res.ok == false and res.reason == "Nothing selected" and #log == 3, "a click with nothing selected abandons nothing")
ok(s.abandonedCount == 3, "session counts what it abandoned")
ok(s:toggle(1001) == false and s:selectedCount() == 0, "an abandoned quest cannot be checked again")

-- toggle mid-countdown
s = sessionItems()
log = {}
s:stepAbandon(false, fn)
s:toggle(1003)
ok(s:selectedCount() == 1 and s:buttonLabel() == "Abandon 1 quest", "unchecking mid-countdown updates the label")
res = s:stepAbandon(false, fn)
ok(res.ok and res.qid == 1002 and res.finished and #log == 2, "the remaining checked quest is the next one")
s:toggle(1003)
ok(s:selectedCount() == 1, "an unchecked quest can still be re-checked later")

-- never one-click: a list of many abandons only one per call, whatever the function does
s = ZC.newSession("Big", (function()
    local q = {}
    for i = 1, 12 do q[#q + 1] = quest(3000 + i, { level = 5 }) end
    return q
end)(), player())
calls = 0
for i = 1, 12 do
    local before2 = calls
    s:stepAbandon(false, function() calls = calls + 1 return true end)
    ok(calls == before2 + 1, "click " .. i .. " of 12 makes exactly one abandon call")
end
ok(s:selectedCount() == 0 and calls == 12, "12 clicks cleared 12 quests, never more than one per click")

-- countdown wording and next quest
s = sessionItems()
ok(s:countdownLabel() == "Abandon 3 quests" and s:nextQuestID() == 1001 and not s:isDone(), "before any abandon: plain label, next quest is the first checked")
s:stepAbandon(false, fn)
ok(s:countdownLabel() == "Abandon 2 quests left" and s:nextQuestID() == 1002, "after one: 'Abandon 2 quests left', next is 1002")
s:stepAbandon(false, fn)
ok(s:countdownLabel() == "Abandon 1 quest left" and s:nextQuestID() == 1003, "'Abandon 1 quest left' (singular)")
s:stepAbandon(false, fn)
ok(s:countdownLabel() == "Done" and s:isDone() and s:nextQuestID() == nil, "after the last: 'Done'")
s = sessionItems()
ok(not s:isDone() and s:nextQuestID() == 1001, "a fresh session is not done")
s:setChecked(1001, false) s:setChecked(1002, false) s:setChecked(1003, false)
ok(s:countdownLabel() == "Abandon 0 quests" and not s:isDone() and s:nextQuestID() == nil, "nothing selected and nothing abandoned: 'Abandon 0 quests', not Done")

-- failure handling
s = sessionItems()
res = s:stepAbandon(false, function() return false, "Client refused" end)
ok(res.ok == false and res.reason == "Client refused" and res.qid == 1001 and s:selectedCount() == 3, "a refused abandon keeps the quest selected and reports why")
res = s:stepAbandon(false, function() error("boom") end)
ok(res.ok == false and s:selectedCount() == 3, "an abandon function that errors keeps the quest selected")
res = s:stepAbandon(false, function() return nil end)
ok(res.ok == false and res.reason == "Could not abandon it" and s:selectedCount() == 3, "a nil answer is a failure")

-- irreversible quests go last
s = ZC.newSession("Westfall", {
    quest(4001, { title = "Item one", level = 5, zone = "Westfall", startedByItem = true }),
    quest(4002, { title = "Plain one", level = 6, zone = "Westfall" }),
}, player())
s:setChecked(4001, true)
log = {}
s:stepAbandon(false, fn)
s:stepAbandon(false, fn)
ok(log[1] == 4002 and log[2] == 4001, "reversible quests are abandoned before irreversible ones")

-- quests already gone from the log are skipped without an abandon call
s = ZC.newSession("Loch Modan", {
    quest(5001, { level = 5 }), quest(5002, { level = 6 }),
}, player({ inLog = function(q) return q == 5002 end }))
log = {}
res = s:stepAbandon(false, fn)
ok(res.ok and res.qid == 5002 and #log == 1 and log[1] == 5002 and s:get(5001).gone, "a quest no longer in the log is dropped from the list without a call")
ok(res.remaining == 0 and res.finished, "and the countdown ends")

-- default abandon uses the client calls in the right order, once
local order = {}
C_QuestLog = {
    SetSelectedQuest = function(q) order[#order + 1] = "select" .. q end,
    SetAbandonQuest = function() order[#order + 1] = "set" end,
    AbandonQuest = function() order[#order + 1] = "abandon" end,
}
s = ZC.newSession("Loch Modan", { quest(6001, { level = 5 }), quest(6002, { level = 6 }) }, player())
res = s:stepAbandon(false)
ok(res.ok and table.concat(order, ",") == "select6001,set,abandon", "default abandon: select, set, abandon, once per click (" .. table.concat(order, ",") .. ")")
C_QuestLog = nil
local rok, rwhy = ZC.abandonQuest(1)
ok(rok == false and rwhy == "No abandon call here", "no client calls: abandon fails cleanly")
GetNumQuestLogEntries = function() return 2 end
GetQuestLogTitle = function(i) if i == 1 then return "H", 0, 0, true else return "Q", 5, 0, false, false, false, false, 7001 end end
SelectQuestLogEntry = function(i) order[#order + 1] = "sel" .. i end
SetAbandonQuest = function() order[#order + 1] = "SA" end
AbandonQuest = function() order[#order + 1] = "AQ" end
order = {}
rok = ZC.abandonQuest(7001)
ok(rok == true and table.concat(order, ",") == "sel2,SA,AQ", "classic calls: select the log slot, set, abandon")
rok, rwhy = ZC.abandonQuest(7999)
ok(rok == false and rwhy == "Not in the quest log", "a quest not in the log is not abandoned")
GetNumQuestLogEntries, GetQuestLogTitle, SelectQuestLogEntry, SetAbandonQuest, AbandonQuest = nil, nil, nil, nil, nil

-- live context and reward reader are guarded
local lc = ZC.liveContext()
ok(type(lc) == "table" and lc.level == nil and lc.inCombat == false, "liveContext outside the game gives an empty, safe context")
UnitLevel = function() return 33 end
UnitXPMax = function() return 50000 end
GetQuestGreenRange = function() return 7 end
GetRealZoneText = function() return "Wetlands" end
lc = ZC.liveContext()
ok(lc.level == 33 and lc.xpMax == 50000 and lc.greyGap == 7 and lc.zone == "Wetlands" and lc.faction == "Alliance", "liveContext reads level, XP bar, green range, zone and faction")
UnitLevel, UnitXPMax, GetQuestGreenRange, GetRealZoneText = nil, nil, nil, nil
ok(ZC.liveReward(1) == nil, "liveReward is nil outside the game")
local worn = { [5] = "worn" }
local info = {
    chestA = { "Plate", "chestA", 2, 30, 20, "Armor", "Plate", 1, "INVTYPE_CHEST", "icon", 300 },
    worn = { "Old", "worn", 2, 20, 10, "Armor", "Plate", 1, "INVTYPE_CHEST", "icon", 50 },
    junk = { "Junk", "junk", 1, 5, 1, "Misc", "Junk", 1, "", "icon", 700 },
}
local api = {
    itemInfo = function(l) local t = info[l] return unpack(t) end,
    equipped = function(_, slot) return worn[slot] end,
}
ok(ZC.isUpgrade("chestA", api) == true, "an item level 30 chest beats a worn level 20 chest")
worn[5] = nil
ok(ZC.isUpgrade("chestA", api) == true, "an empty slot makes any item an upgrade")
worn[5] = "chestA"
ok(ZC.isUpgrade("chestA", api) == false, "an equal item is not an upgrade")
ok(ZC.isUpgrade("junk", api) == false, "an item with no slot is not an upgrade")
local picked = {}
local rapi = {
    select = function(i) picked[#picked + 1] = i end,
    money = function() return 4000 end, xp = function() return 900 end,
    numChoices = function() return 2 end, numRewards = function() return 0 end,
    link = function(kind, i) return i == 1 and "chestA" or "junk" end,
    itemInfo = api.itemInfo, equipped = function() return "worn" end,
}
local rw = ZC.liveReward(4, rapi)
ok(rw and rw.copper == 4000 and rw.xp == 900 and #rw.choices == 2 and rw.choices[1].upgrade == true and rw.choices[2].sellValue == 700,
    "liveReward reads coin, XP, choices, upgrade flag and sell value")
ok(picked[1] == 4, "liveReward selects the log entry it reads")
it = ZC.classify(quest(8001, { reward = rw }), player())
ok(has(it, "reward_upgrade") and it.verdict == "Keep", "a live reward with an upgrade makes the quest Keep")

io.write(string.format("%d passed, %d failed\n", passed, failed))
if failed > 0 then os.exit(1) end
