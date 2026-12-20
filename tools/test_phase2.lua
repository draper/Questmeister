-- Phase 2 checks: Data/Sources/Own.lua + Data/Data.lua wiring, negative guide-favor penalty,
-- and removal of the optional external routing hook.
-- Usage: lua5.1 tools/test_phase2.lua [repo]
local REPO = arg[1] or "."
local passed, failed = 0, 0
local function ok(cond, name)
    if cond then passed = passed + 1 io.write("PASS ", name, "\n")
    else failed = failed + 1 io.write("FAIL ", name, "\n") end
end

local load = dofile(REPO .. "/tools/layers_load.lua")
local QM = load(REPO)
local Bus, D, Own = QM.Bus, QM.Data.Port, QM.Data.Own
local Est, Opt, Exp = QM.Logic.Estimate, QM.Logic.Optimizer, QM.Logic.Explain

-- 1. Own + Data/Data.lua wiring: QuestFactsRead works with Own alone (no fallback feed).
local got
local tok = Bus.Subscribe("Logic", "QuestFactsLoaded", function(ev) got = ev end)
D.Start({ feed = nil, store = {} })
Bus.Publish("Logic", "QuestFactsRead", { questIds = { 1179, 999999 }, requestId = "own-only" })
ok(got and got.ok ~= false and #got.facts == 1 and got.facts[1].questId == 1179, "QuestFactsRead serves 1179 from Own with no fallback feed")
ok(got and got.missing and got.missing[1] == 999999, "unscanned quest reported in missing when no fallback feed")

-- 2. Own.Merge utility: Own fields win over secondary record, secondary fills uncaptured fields, diffs logged.
Own.Reset()
local own1179 = Own.Facts(1179)
local fb1179 = {
    questId = 1179, name = "The Brassbolts Brothers", level = 31, requiredLevel = 28, xp = 2450,
    giver = { actor = "npc:2092", name = "Pilot Longbeard", uiMapId = 1455, x = 0.725, y = 0.935 },
    turnIn = { actor = "npc:4453", name = "Wizzle Brassbolts", uiMapId = 1441, x = 0.781, y = 0.771 },
}
local f1179 = Own.Merge(own1179, fb1179)
ok(f1179.level == 30 and f1179.name == "The Brassbolts Brothers" and f1179.xp == 2523, "Own level (30) and captured xp (2523) win over fallback")
ok(f1179.source == "own+fallback" and f1179.available == "yes", "merged record carries own+fallback source and available=yes")
ok(f1179.giver and f1179.giver.x and f1179.giver.x > 0.72 and f1179.giver.uiMapId == 1455, "giver spot merges own map/actor with fallback coords")
ok(Own.diffs[1179] and Own.diffs[1179].level and Own.diffs[1179].level.own == 30 and Own.diffs[1179].level.fallback == 31, "diff logged when Own disagrees with fallback")
local f555 = Own.Merge(nil, { questId = 555, name = "Fallback Quest" })
ok(f555.questId == 555 and f555.name == "Fallback Quest", "nil own record returns secondary record cleanly")

-- 3. Negative guide-favor scoring when absent from both guides.
local fAbs, gAbs, gfAbs = Est.Favor({ favor = "absent", levelBand = "28-32" }, 30)
ok(fAbs == "absent" and gAbs == 0.90 and gfAbs == 0.90, "explicit absent row gives 0.90 negative adjustment in band")
local _, _, gfFar = Est.Favor({ favor = "absent", levelBand = "28-32" }, 36)
ok(gfFar == 1, "absent adjustment fades back to 1 four levels outside band")
local fAct, gAct, gfAct = Est.Favor(nil, 30, true)
ok(fAct == "absent" and gAct == 0.90 and gfAct == 0.90, "missing row with favorActive=true gets absent (0.90) penalty")
local fOff, gOff, gfOff = Est.Favor(nil, 30, false)
ok(fOff == "none" and gOff == 1 and gfOff == 1, "missing row with favorActive=false stays neutral (1.0)")

local spot = { uiMapId = 1441, x = 0.5, y = 0.5, world = { wx = 0, wy = 0, instance = 1 } }
local qSample = {
    questId = 1179, name = "Sample", level = 30, requiredLevel = 28, xp = 2450,
    giver = spot, turnIn = spot, objectives = { { type = "monster", count = 8, locations = { spot } } },
}
local function mkCtx(extra)
    local c = {
        level = 30, xp = 0, xpMax = Est.LEVEL_XP[30], rested = 0, position = spot, uiMapId = 1441,
        cells = {}, who = {}, favor = {}, progress = {}, inLog = {}, complete = {}, completed = {},
        hidden = {}, travelFactor = function() return 1 end, legCache = {},
    }
    for k, v in pairs(extra or {}) do c[k] = v end
    return c
end
local sNeutral = Est.Quest(qSample, mkCtx())
local sAbsent = Est.Quest(qSample, mkCtx({ favorActive = true }))
ok(sAbsent.xpPerMin < sNeutral.xpPerMin and sAbsent.xp.total == sNeutral.xp.total,
   "absent penalty lowers xpPerMin without changing XP or hiding the quest")
ok(sAbsent.guide.favor == "absent" and sAbsent.guide.Gfaded == 0.90, "score records guide.favor=absent and Gfaded=0.90")

local ctxPriv = Opt.Context({ player = { level = 30 }, favor = {}, favorSource = "private" })
ok(ctxPriv.favorActive == true, "Opt.Context enables favorActive when favorSource == private")
local ctxPub = Opt.Context({ player = { level = 30 }, favor = {}, favorSource = "public" })
ok(ctxPub.favorActive == false, "Opt.Context keeps favorActive false for empty public table")

local whyLow = Exp.Reason({ questIds = { 1179 }, stops = { {} }, xp = 2450, xpPerMin = 200, breakdown = { guideFactor = 0.90 } }, 150)
ok(whyLow:match("low guide favor") ~= nil, "Explain.Reason notes low guide favor when guideFactor < 0.98")

-- 3b. Missing row with favorActive: fade uses the quest's own level when the row is absent.
local _, _, gfMiss0 = Est.Favor(nil, 30, true, 30)
local _, _, gfMiss2 = Est.Favor(nil, 32, true, 30)
local _, _, gfMiss4 = Est.Favor(nil, 34, true, 30)
local _, _, gfMiss6 = Est.Favor(nil, 24, true, 30)
ok(gfMiss0 == 0.90, "missing row at quest level stays 0.90")
ok(math.abs(gfMiss2 - 0.95) < 1e-9, "missing row two levels from quest level fades halfway (0.95)")
ok(gfMiss4 == 1.00 and gfMiss6 == 1.00, "missing row four or more levels from quest level returns 1.00")
local function fadedAt(playerLevel)
    return Est.Quest(qSample, mkCtx({ level = playerLevel, favorActive = true, favor = {} })).guide.Gfaded
end
ok(fadedAt(30) == 0.90, "Estimate.Quest: absent quest at player level 30 keeps 0.90")
ok(math.abs(fadedAt(32) - 0.95) < 1e-9, "Estimate.Quest: absent quest two levels away fades to 0.95")
ok(fadedAt(34) == 1.00 and fadedAt(36) == 1.00, "Estimate.Quest: absent quest four or more levels away returns 1.00")

-- 3c. Own objectives merge per objective over the fallback list.
local fbObjs = {
    { n = 1, type = "monster", count = 8, targets = { 1234 }, dropRate = 0.5 },
    { n = 2, type = "item", count = 3, targets = { 5678 } },
}
local ownObjs = {
    { n = 1, type = "other", locations = { spot } },
}
local mObj = Own.Merge({ questId = 1179, objectives = ownObjs }, { questId = 1179, objectives = fbObjs })
local mo = mObj.objectives
ok(mo and #mo == 2, "objective merge keeps fallback objectives that our own capture lacks")
ok(mo[1].type == "monster" and mo[1].count == 8 and mo[1].targets[1] == 1234 and mo[1].dropRate == 0.5,
   "partial own objective keeps fallback type, count, targets and drop rate")
ok(mo[1].locations and mo[1].locations[1] == spot, "own objective location wins in the merged objective")
ok(mo[2].type == "item" and mo[2].count == 3, "unmatched fallback objective is kept as is")
local mNoFb = Own.Merge({ questId = 1179, objectives = ownObjs }, { questId = 1179 })
ok(mNoFb.objectives == ownObjs, "own objectives used as is when fallback has none")

-- 4. External routing hook removed from addon and toc.
local function readAll(path)
    local fh = io.open(path, "rb")
    if not fh then return "" end
    local s = fh:read("*a")
    fh:close()
    return s
end
local toc = readAll(REPO .. "/Questmeister/Questmeister.toc")
ok(not toc:lower():match("shortest" .. "path"), "Questmeister.toc has no outside router reference")
ok(toc:match("Data/Gen/Manifest%.lua") and toc:match("Data/Sources/Own%.lua"), "Questmeister.toc wires Data/Gen and Data/Sources/Own.lua")
for _, name in ipairs({ "Core.lua", "Routing.lua", "Navigation.lua", "Picker.lua", "ZoneFeed.lua", "TurnIns.lua", "PickList.lua", "Panel.lua", "Lanes.lua", "Guide.lua" }) do
    local src = readAll(REPO .. "/Questmeister/" .. name)
    ok(not src:match("Shortest" .. "PathForever") and not src:match("spfApi") and not src:match("shortest" .. "PathIntegration"),
       name .. " has no external routing hook")
end

-- Native Questmeister.RouteTo delegates to QM.NAV.G.Start.
local startedStops
local RQM = { log = function() end, pcallVal = function(f, ...) return f(...) end, public = function(v) return v end,
              settingOn = function() return true end,
              NAV = { G = { Start = function(stops) startedStops = stops return true end } } }
local rChunk = assert(loadfile(REPO .. "/Questmeister/Routing.lua"))
rChunk("Questmeister", RQM)
local routed = Questmeister.RouteTo(1455, 0.725, 0.935, "Pilot Longbeard")
ok(routed == true and startedStops and #startedStops == 1 and startedStops[1].map == 1455,
   "Questmeister.RouteTo routes natively via NAV.G.Start")

-- 3d. Questmeister.toc lists every Data/Gen/Zone_*.lua shard on disk.
local tocText = readAll(REPO .. "/Questmeister/Questmeister.toc")
local tocShards = {}
for name in tocText:gmatch("Data/Gen/(Zone_%d+%.lua)") do tocShards[name] = true end
local listing = io.popen("ls " .. REPO .. "/Questmeister/Data/Gen 2>/dev/null")
local diskShards, missingShards = 0, {}
local listed = listing and listing:read("*a") or ""
for name in listed:gmatch("[^\r\n]+") do
    if name:match("^Zone_%d+%.lua$") then
        diskShards = diskShards + 1
        if not tocShards[name] then missingShards[#missingShards + 1] = name end
    end
end
ok(diskShards > 0 and #missingShards == 0,
   "Questmeister.toc lists every Data/Gen/Zone_*.lua shard on disk (" .. diskShards .. " shards, " .. #missingShards .. " missing)")

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end

