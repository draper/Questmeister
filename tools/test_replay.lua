-- Replay gate on every start state: a simulated player
-- runs each policy for an hour from the same start, in the model world (true speeds equal the
-- calibrated ones) and in a perturbed true world (objective speed, travel, mob density and the
-- farming rate off by up to 30%, unknown to the engine). In both worlds the engine must be at
-- least 2% faster than the engine on main over the set, no state more than 5% slower, and not
-- under the mob-farming baseline, the single-quest ranking or the tracker's order on any state.
-- Its prediction for the first bundle must land near what the simulated player took.
-- Usage: lua5.1 tools/test_replay.lua <repo>   (tables: lua5.1 tools/replay.lua <repo>)

local REPO = arg[1] or "."
local passed, failed = 0, 0
local function ok(cond, name)
    if cond then passed = passed + 1 io.write("PASS ", name, "\n")
    else failed = failed + 1 io.write("FAIL ", name, "\n") end
end
-- Contested case: the true farming rate is derived from logged kill-only XP (through Dec 31 2026),
-- excluding turn-in, exploration and rested bonus XP.
--   Smelly: 34494 XP over 9859.54 s = 209.9 XP/min
--   Knore:  20006 XP over 5050.22 s = 237.7 XP/min
-- With no character data, pool both by farming time:
--   (34494 + 20006) / (9859.54 + 5050.22) * 60 = 219.32 XP/min.
-- An even-level mob gives 5 * level + 45 XP. Over the same sessions that value averages 214.51 XP
-- for these characters (about level 34). At the contested case's level 18 it is 5 * 18 + 45 = 135.
--   true farming at level 18 = 219.32 * 135 / 214.5126 = 138.02 XP/min.
-- The perturbed world still applies its own farming factor. The engine plans with its own estimate.
-- The pooled no-data fraction (212 XP/min at the level 30 hub) fails this case in the perturbed world,
-- so no-data farming falls back to WAIT_SHARE.

local load = dofile(REPO .. "/tools/layers_load.lua")
local QM = load(REPO)
local W = dofile(REPO .. "/tools/optimizer_world.lua")
W.Attach(QM)
local Sim = dofile(REPO .. "/tools/replay_sim.lua")
Sim.Attach(QM)
local states = dofile(REPO .. "/tools/fixtures/replay/synthetic.lua")(W)

for _, world in ipairs({ { name = "model", perturbed = false }, { name = "perturbed", perturbed = true } }) do
    local t0 = os.clock()
    local rows = Sim.All(W, states, false, world.perturbed)
    ok(#rows == #states, world.name .. ": replayed all " .. #rows .. " start states")
    for _, r in ipairs(rows) do
        io.write(string.format("  %-12s engine %d, main %d, tracker %d, single %d, farm %d XP/hr\n", r.name, r.engine,
                               r.main, r.tracker, r.single, r.farm))
        ok(r.engine >= r.main * (1 - Sim.GATE.slower), world.name .. " " .. r.name .. ": not more than 5% slower than main")
        for _, b in ipairs({ "tracker", "single", "farm" }) do
            ok(r.engine >= r[b] * (1 - Sim.GATE.tie), world.name .. " " .. r.name .. ": not under the " .. b .. " baseline")
        end
        if not world.perturbed and r.predicted and r.simulated and r.simulated > 0 then
            ok(math.abs(r.predicted / r.simulated - 1) <= 0.15, r.name .. ": first bundle predicted within 15% of the replay")
        end
    end
    local pass, _, gain = Sim.Gate(rows)
    ok(gain >= Sim.GATE.faster, string.format("%s: engine %.1f%% faster than main over the set (2%% needed)", world.name,
                                              gain * 100))
    ok(pass, world.name .. ": ship gate on the full set")
    io.write(string.format("  %s world in %.0f ms\n", world.name, (os.clock() - t0) * 1000))
end

-- Same start, same result: the replay is deterministic.
local start = Sim.Start(W, states[1])
ok(Sim.Run(start, "engine") == Sim.Run(start, "engine"), "replay is deterministic")

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
