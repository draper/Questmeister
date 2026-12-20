-- Shipped guide favor table: a quest picked by both guides gets 1.25 inside its band, a quest
-- absent from both gets 0.90 when the table is active, both fade to 1.00 four levels outside
-- the band, and quests no guide covers get 0.90. An empty public table stays neutral.
-- Usage: lua5.1 tools/test_guide_favor_scoring.lua <repo>

local REPO = arg[1] or "."
local passed, failed = 0, 0
local function ok(cond, name)
    if cond then passed = passed + 1 io.write("PASS ", name, "\n")
    else failed = failed + 1 io.write("FAIL ", name, "\n") end
end
local function near(a, b) return math.abs(a - b) < 1e-9 end
local load = dofile(REPO .. "/tools/layers_load.lua")
local QM = load(REPO)
local F, D, Bus = QM.Data.GuideFavor, QM.Data.Port, QM.Bus
local Est, Opt = QM.Logic.Estimate, QM.Logic.Optimizer

local kept, refused = F.Load(QM.Data.GuideFavorData, "public")
ok(kept > 0 and refused == 0, "shipped table loads (" .. kept .. " rows)")

local function rowWith(favor)
    for _, row in ipairs(F.rows) do if row.favor == favor then return row end end
end
local both, absent, none = rowWith("both"), rowWith("absent"), rowWith("none")
ok(both and absent and none == nil, "shipped table has both and absent rows, and no neutral none rows")

local function bounds(b) local lo, hi = b:match("^(%d+)%-(%d+)$") return tonumber(lo), tonumber(hi) end

-- Lookup through the same path the optimizer uses: GuidePicksRead -> GuidePicksLoaded.
Bus.Reset()
D.Start({ store = {} })
local got
Bus.Subscribe("Logic", "GuidePicksLoaded", function(p) got = p end)
local function lookup(id, level)
    Bus.Publish("Logic", "GuidePicksRead", { questIds = { id }, level = level })
    local rows = {}
    for _, r in ipairs(got.rows or {}) do rows[r.questId] = r end
    return rows[id], got.source
end

local lo, hi = bounds(both.levelBand)
local row, source = lookup(both.questId, lo)
ok(source == "public-rows", "populated public table is reported as public-rows (" .. tostring(source) .. ")")
local f, G, Gf = Est.Favor(row, lo)
ok(f == "both" and near(G, 1.25) and near(Gf, 1.25), "quest " .. both.questId .. " picked by both: 1.25 at band start " .. lo)
f, G, Gf = Est.Favor(lookup(both.questId, hi), hi)
ok(f == "both" and near(Gf, 1.25), "quest picked by both: 1.25 at band end " .. hi)
local _, _, GfOut2 = Est.Favor(row, hi + 2)
ok(near(GfOut2, 1.125), "quest picked by both: two levels above band fades halfway (1.125), got " .. tostring(GfOut2))
local _, _, GfOut4 = Est.Favor(row, hi + 4)
ok(near(GfOut4, 1), "quest picked by both: four levels above band fades to 1.00")
local below
for _, r in ipairs(F.rows) do
    local rlo = tonumber(r.levelBand:match("^(%d+)"))
    if r.favor == "both" and rlo >= 5 then below = r break end
end
local blo = tonumber(below.levelBand:match("^(%d+)"))
local _, _, GfBelow = Est.Favor(below, blo - 4)
ok(near(GfBelow, 1), "quest " .. below.questId .. " picked by both: four levels below band " .. below.levelBand .. " fades to 1.00")

local alo, ahi = bounds(absent.levelBand)
local arow = lookup(absent.questId, alo)
f, G, Gf = Est.Favor(arow, alo)
ok(f == "absent" and near(G, 0.90) and near(Gf, 0.90), "quest " .. absent.questId .. " absent from both: 0.90 inside band " .. absent.levelBand)
local _, _, A2 = Est.Favor(arow, ahi + 2)
ok(near(A2, 0.95), "quest absent from both: two levels above band fades halfway (0.95), got " .. tostring(A2))
local _, _, A4 = Est.Favor(arow, ahi + 4)
ok(near(A4, 1), "quest absent from both: four levels outside band fades to 1.00")

local noneCount = 0
for _, r in ipairs(F.rows) do if r.favor == "none" then noneCount = noneCount + 1 end end
ok(noneCount == 0, "shipped table has no neutral none rows (" .. noneCount .. ")")
for _, qid in ipairs({ 2, 81735 }) do
    local band0 = 26
    local r2 = lookup(qid, band0 + 1)
    f, G, Gf = Est.Favor(r2, band0 + 1, true)
    ok(r2 ~= nil and f == "absent" and near(Gf, 0.90), "quest " .. qid .. " included by neither guide: absent, 0.90, got " .. tostring(f) .. " " .. tostring(Gf))
end

-- Optimizer context: populated public table active, empty public table neutral.
local ctxPub = Opt.Context({ player = { level = 10 }, favor = {}, favorSource = source })
ok(ctxPub.favorActive == true, "Opt.Context activates favor for a populated public table")
local ctxEmpty = Opt.Context({ player = { level = 10 }, favor = {}, favorSource = "public" })
ok(ctxEmpty.favorActive == false, "Opt.Context keeps an empty public table neutral")
local fMiss, _, GfMiss = Est.Favor(nil, 10, ctxPub.favorActive, 10)
ok(fMiss == "absent" and near(GfMiss, 0.90), "with the table active, a quest with no row is absent (0.90)")

-- Score effect: the both row raises XP per minute, the absent row lowers it, XP unchanged.
local spot = { uiMapId = 1429, x = 0.5, y = 0.5 }
local function score(favorRow, level, active)
    local q = { questId = 900001, name = "Sample", level = level, requiredLevel = 1, xp = 500,
                giver = spot, turnIn = spot, objectives = { { type = "monster", count = 8, locations = { spot } } } }
    local ctx = { level = level, xp = 0, xpMax = Est.LEVEL_XP[level], rested = 0, position = spot, uiMapId = 1429,
                  cells = {}, who = {}, favor = favorRow and { [q.questId] = favorRow } or {}, favorActive = active,
                  progress = {}, inLog = {}, complete = {}, completed = {}, hidden = {},
                  travelFactor = function() return 1 end, legCache = {} }
    return Est.Quest(q, ctx)
end
local mid = math.floor((lo + hi) / 2)
local sNeutral = score(nil, mid, false)
local sBoth = score({ questId = 900001, levelBand = both.levelBand, favor = "both" }, mid, true)
local sAbsent = score({ questId = 900001, levelBand = absent.levelBand, favor = "absent" }, math.floor((alo + ahi) / 2), true)
local sAbsentNeutral = score(nil, math.floor((alo + ahi) / 2), false)
ok(sBoth.xpPerMin > sNeutral.xpPerMin and near(sBoth.xp.total, sNeutral.xp.total), "both raises XP per minute, XP unchanged")
ok(sAbsent.xpPerMin < sAbsentNeutral.xpPerMin and near(sAbsent.xp.total, sAbsentNeutral.xp.total), "absent lowers XP per minute, XP unchanged")
ok(near(sBoth.guide.Gfaded, 1.25) and near(sAbsent.guide.Gfaded, 0.90), "scores record Gfaded 1.25 and 0.90")

-- The build-time extractor is not loaded by the addon.
local toc = io.open(REPO .. "/Questmeister/Questmeister.toc"):read("*a")
ok(not toc:match("extract_guide_favor"), "extractor is not listed in the .toc")
ok(Bus.errors == 0, "no handler errors (" .. tostring(Bus.lastError) .. ")")

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
