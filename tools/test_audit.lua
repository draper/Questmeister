-- Audit log (measurement only): predictions against outcomes per character, capped, and the
-- /qm audit summary. Usage: lua5.1 tools/test_audit.lua <repo>

local REPO = arg[1] or "."
local passed, failed = 0, 0
local function ok(cond, name)
    if cond then passed = passed + 1 io.write("PASS ", name, "\n")
    else failed = failed + 1 io.write("FAIL ", name, "\n") end
end
local load = dofile(REPO .. "/tools/layers_load.lua")
local QM = load(REPO)
local A = QM.Logic.Audit

local a = A.New()
local function score(id, xp, min, why, name)
    return { questId = id, name = name, xp = { total = xp }, minutes = { total = min }, confidence = { why = why or {} } }
end
A.Plan(a, "Knore", { picks = { { members = { score(1, 1000, 10, { "estimated XP" }, "Alpha") } },
                               { members = { score(2, 500, 5, { "routing fallback" }, "Beta") } } } }, 0, true)
A.Accept(a, "Knore", 1, 60)
local r1 = A.TurnIn(a, "Knore", 1, 60 + 12 * 60, 1100, true)
ok(r1.predXp == 1000 and r1.xp == 1100 and math.abs(r1.minutes - 12) < 1e-9, "a turned-in pick keeps predicted and actual XP and minutes from accept")
A.Accept(a, "Knore", 2, 1000)
local r2 = A.TurnIn(a, "Knore", 2, 1000 + 10 * 60, 400, true)
ok(r2.why == "routing fallback", "the prediction's reasons are kept for the worst misses")
local r3 = A.TurnIn(a, "Knore", 3, 5000, 300, false)
ok(r3.picked == false and r3.predXp == nil and r3.xp == 300, "a completed quest that was not a pick is recorded without a prediction")
ok(#A.Char(a, "Other").done == 0, "the log is per character")

local lines = A.Lines(a, "Knore", 2, 6000)
local text = table.concat(lines, "\n")
ok(text:find("XP error: median", 1, true) and text:find("Time error: median", 1, true), "/qm audit gives median and mean error for XP and time")

local lastBlock = text:match("Last 2:.-Worst misses")
ok(lastBlock ~= nil and lastBlock:find("Beta", 1, true) ~= nil and lastBlock:find("Alpha", 1, true) == nil, "/qm audit lists the last N quests")
ok(text:find("Worst misses:", 1, true) and text:find("routing fallback", 1, true), "/qm audit lists the worst misses with reasons")
ok(text:find("measurement only", 1, true), "the summary says it is measurement only")
ok(A.Median({ 3, 1, 2 }) == 2 and A.Median({ 1, 2, 3, 4 }) == 2.5, "median")

local c = A.Char(a, "Cap")
for i = 1, A.CAP + 25 do A.TurnIn(a, "Cap", i, i * 10, 100, true) end
ok(#c.done == A.CAP, "the log is capped at " .. A.CAP .. " quests")

-- Scoring does not read the audit.
local function readAll(p) local f = io.open(p, "rb") if not f then return "" end local s = f:read("*a") f:close() return s end
local clean = true
for _, f in ipairs({ "Estimate", "Bundles", "Learn", "Rules" }) do
    if readAll(REPO .. "/Questmeister/Logic/" .. f .. ".lua"):find("Audit", 1, true) then clean = false end
end
ok(clean, "the estimator, bundles, learning and rules never read the audit")

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
