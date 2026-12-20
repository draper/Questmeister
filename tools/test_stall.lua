-- StallWatch rules: slow against the plan, no XP, deaths over the limit and a dry zone; away
-- time is dropped and each rule stays quiet after it fires (OPTIMIZER.md 9.3).
-- Usage: lua5.1 tools/<this file> <repo>

local REPO = arg[1] or "."
local passed, failed = 0, 0
local function ok(cond, name)
    if cond then passed = passed + 1 io.write("PASS ", name, "\n")
    else failed = failed + 1 io.write("FAIL ", name, "\n") end
end
local function near(a, b, eps) return type(a) == "number" and type(b) == "number" and math.abs(a - b) <= (eps or 1e-6) end
local load = dofile(REPO .. "/tools/layers_load.lua")
local QM = load(REPO)
local W = dofile(REPO .. "/tools/optimizer_world.lua")
W.Attach(QM)
local L = QM.Logic
local E, Lr, B, Opt, St, X, Rules = L.Estimate, L.Learn, L.Bundles, L.Optimizer, L.Stall, L.Explain, L.Rules

local function run(w, from, to, step, xpEach)
    for t = from, to, step do
        St.Tick(w, t)
        if xpEach and xpEach > 0 then St.Xp(w, xpEach) end
    end
end
-- Rule 1: under half the plan's pace for 20 active minutes.
local w1 = St.New(Rules.Merge())
St.Plan(w1, 200)
run(w1, 0, 21 * 60, 60, 80)          -- 80 XP a minute against 200 planned
local s1 = St.Check(w1)
ok(s1 and s1.rule == "slow" and s1.expected == 200, "slow pace fires rule 1")
ok(St.Check(w1) == nil, "the same rule stays quiet right after")
-- On pace: nothing.
local w2 = St.New(Rules.Merge())
St.Plan(w2, 200)
run(w2, 0, 21 * 60, 60, 220)
ok(St.Check(w2) == nil, "on pace: no stall")
-- Rule 2: no XP for 10 active minutes.
local w3 = St.New(Rules.Merge())
run(w3, 0, 11 * 60, 30, 0)
local s3 = St.Check(w3)
ok(s3 and s3.rule == "noXp", "no XP for 10 active minutes fires rule 2")
-- Away time does not count.
local w4 = St.New(Rules.Merge())
St.Tick(w4, 0)
St.Tick(w4, 3600)                     -- an hour away
St.Tick(w4, 3660)
ok(w4.active == 60 and St.Check(w4) == nil, "gaps over two minutes are away time")
-- Rule 3: deaths over the limit after 30 active minutes.
local w5 = St.New(Rules.Merge({ maxDeathsPerHour = 1 }))
for t = 0, 31 * 60, 60 do St.Tick(w5, t) St.Xp(w5, 300) if t == 600 or t == 1200 or t == 1500 then St.Death(w5) end end
local s5 = St.Check(w5)
ok(s5 and s5.rule == "deaths", "three deaths in 31 minutes fires rule 3")
-- Rule 4: dry zone.
local w6 = St.New(Rules.Merge())
St.Tick(w6, 0) St.Tick(w6, 60) St.Xp(w6, 100)
St.SetDry(w6, true)
local s6 = St.Check(w6)
ok(s6 and s6.rule == "dry", "a dry zone fires rule 4")
-- A stall means slower execution than planned, never a judgment on a quest: the plan rate
-- comes from the plan itself.
local w7 = St.New(Rules.Merge())
St.Plan(w7, 100)
run(w7, 0, 21 * 60, 60, 60)
ok(St.Check(w7) == nil, "60 per minute against a plan of 100 is not a stall")

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
