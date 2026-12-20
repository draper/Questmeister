-- Replays the invented start states with every policy and prints the ship gate,
-- once in the model world and once in a perturbed true world (tools/replay_sim.lua, Sim.Truth).
-- Usage: lua5.1 tools/replay.lua [repo] [--short] [--save-baseline]
--   --short          only the states marked short
--   --save-baseline  write tools/replay_baseline.tsv from this run
local REPO, SHORT, SAVE = ".", false, false
for _, a in ipairs(arg or {}) do
    if a == "--short" then SHORT = true elseif a == "--save-baseline" then SAVE = true else REPO = a end
end

local load = dofile(REPO .. "/tools/layers_load.lua")
local QM = load(REPO)
local W = dofile(REPO .. "/tools/optimizer_world.lua")
W.Attach(QM)
local Sim = dofile(REPO .. "/tools/replay_sim.lua")
Sim.Attach(QM)
local states = dofile(REPO .. "/tools/fixtures/replay/synthetic.lua")(W)

local function report(title, perturbed)
    local t0 = os.clock()
    local rows = Sim.All(W, states, SHORT, perturbed)
    local ms = (os.clock() - t0) * 1000
    io.write(title, "\n")
    io.write(string.format("%-12s %8s %8s %8s %8s %8s %7s %9s\n", "state", "engine", "main", "tracker", "single", "farm",
                           "vs main", "pred/sim"))
    for _, r in ipairs(rows) do
        io.write(string.format("%-12s %8d %8d %8d %8d %8d %6.1f%% %4.1f/%4.1f\n", r.name, r.engine, r.main, r.tracker, r.single,
                               r.farm, (r.engine / r.main - 1) * 100, r.predicted or 0, r.simulated or 0))
    end
    local pass, fails, gain = Sim.Gate(rows)
    io.write(string.format("set: engine %.1f%% faster than the engine on main; gate %s (%d ms)\n", gain * 100,
                           pass and "PASS" or "FAIL", ms))
    for _, f in ipairs(fails) do io.write("  ", f, "\n") end
    return rows, pass
end

local rows, pass = report("model world", false)
local prow, ppass = report("perturbed true world", true)

if SAVE then
    local f = assert(io.open(REPO .. "/tools/replay_baseline.tsv", "wb"))
    f:write("world\tstate\tengine\tmain\ttracker\tsingle\tfarm\tpredicted\tsimulated\n")
    for _, set in ipairs({ { "model", rows }, { "perturbed", prow } }) do
        for _, r in ipairs(set[2]) do
            f:write(string.format("%s\t%s\t%d\t%d\t%d\t%d\t%d\t%.1f\t%.1f\n", set[1], r.name, r.engine, r.main, r.tracker,
                                  r.single, r.farm, r.predicted or 0, r.simulated or 0))
        end
    end
    f:close()
    io.write("baseline saved to tools/replay_baseline.tsv\n")
end
os.exit((pass and ppass) and 0 or 1)
