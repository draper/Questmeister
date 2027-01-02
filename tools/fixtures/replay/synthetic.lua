-- Invented start states for the replay gate. Each builds a small world of made-up quests around
-- hubs and a start state on it. Nothing here is game data or guide data; the favor rows are
-- invented test values. short = true marks the states the default test run replays.
-- Usage: local states = dofile(REPO .. "/tools/fixtures/replay/synthetic.lua")(W)

return function(W)
    local states = {}
    local function add(name, short, build) states[#states + 1] = { name = name, short = short, build = build } end

    -- Pickups at two hubs, sites around them, nothing in the log.
    add("hub-cluster", true, function()
        local w = W.World(11)
        local z = W.Zone(w, 1431, "Greenvale", 0, 0, 19, 21)
        local qs = W.Fill(w, z, { count = 10, hubs = 2 })
        W.Share(qs[1], qs[2])
        return w, { level = 20, pos = W.Spot(z, 0.5, 0.5) }, W.Cells("char:1", 1431, 20, 1.1, 12)
    end)

    -- Four hubs at both ends of a zone, quests spread wide.
    add("spread-zone", false, function()
        local w = W.World(23)
        local z = W.Zone(w, 1432, "Stonereach", 3000, 0, 26, 28)
        W.Fill(w, z, { count = 12, hubs = 4, spread = 0.9 })
        return w, { level = 27, pos = W.Spot(z, 0.1, 0.1) }, W.Cells("char:1", 1432, 27, 1.0, 12)
    end)

    -- Chains: follow-ups opened by turn-ins, one exclusive pair.
    add("chains", true, function()
        local w = W.World(31)
        local z = W.Zone(w, 1433, "Millbrook", 0, 3000, 14, 16)
        local qs = W.Fill(w, z, { count = 8, hubs = 2 })
        local a = W.Quest(w, { level = 15, xp = W.QuestXp(15), giver = qs[1].turnIn, prereqsAll = { qs[1].questId },
                               objectives = { { type = "monster", count = 8, site = W.Spot(z, 0.4, 0.6), spawns = 15 } } })
        local b = W.Quest(w, { level = 16, xp = W.QuestXp(16), giver = qs[1].turnIn, prereqsAll = { qs[1].questId },
                               objectives = { { type = "object", count = 6, site = W.Spot(z, 0.7, 0.3), spawns = 12 } } })
        a.exclusive, b.exclusive = { b.questId }, { a.questId }
        qs[1].unlocks = { a.questId, b.questId }
        return w, { level = 15, pos = W.Spot(z, 0.3, 0.3) }, W.Cells("char:1", 1433, 15, 0.95, 10)
    end)

    -- Item quests with low true drop rates, most rates unknown to the quest data.
    add("low-drops", false, function()
        local w = W.World(43)
        local z = W.Zone(w, 1434, "Fenmarsh", 3000, 3000, 21, 23)
        W.Fill(w, z, { count = 9, hubs = 2, types = { "item", "item", "monster" }, dropKnown = 0.2 })
        return w, { level = 22, pos = W.Spot(z, 0.5, 0.5) }, W.Cells("char:1", 1434, 22, 1.05, 12)
    end)

    -- Skipped, abandoned and out of order: an early chain quest never done, a later quest from
    -- another branch done, one quest abandoned (it is simply offered again).
    add("skipped", true, function()
        local w = W.World(57)
        local z = W.Zone(w, 1435, "Ashfield", 6000, 0, 23, 25)
        local qs = W.Fill(w, z, { count = 10, hubs = 2 })
        qs[3].prereqsAll = { qs[2].questId }
        qs[2].unlocks = { qs[3].questId }
        return w, { level = 24, pos = W.Spot(z, 0.6, 0.4), completed = { qs[5].questId, qs[9].questId },
                    abandoned = { qs[4].questId } }, W.Cells("char:1", 1435, 24, 1.0, 12)
    end)

    -- A log half done: partial progress and two quests ready to turn in.
    add("in-log", false, function()
        local w = W.World(61)
        local z = W.Zone(w, 1436, "Coldwater", 6000, 3000, 29, 31)
        local qs = W.Fill(w, z, { count = 11, hubs = 3 })
        local log = {}
        for i = 1, 5 do
            local have = {}
            for k, o in ipairs(qs[i].objectives) do have[k] = (i <= 2) and o.count or math.floor(o.count / 2) end
            log[#log + 1] = { id = qs[i].questId, have = have, complete = i <= 2 }
        end
        return w, { level = 30, pos = W.Spot(z, 0.2, 0.8), log = log }, W.Cells("char:1", 1436, 30, 1.0, 12)
    end)

    -- A large rested pool: kill-heavy loops gain.
    add("rested", false, function()
        local w = W.World(71)
        local z = W.Zone(w, 1437, "Brightmoor", 9000, 0, 25, 27)
        W.Fill(w, z, { count = 9, hubs = 2 })
        return w, { level = 26, pos = W.Spot(z, 0.5, 0.5), rested = 30000 }, W.Cells("char:1", 1437, 26, 1.0, 12)
    end)

    -- Few spawns and high counts: respawn waits.
    add("contested", false, function()
        local w = W.World(83)
        local z = W.Zone(w, 1438, "Thornwood", 9000, 3000, 17, 19)
        W.Fill(w, z, { count = 9, hubs = 2, spawnLo = 3, spawnHi = 6 })
        -- The simulated true farming rate comes from logged kill-only XP, not from FarmRate.
        -- Derivation: tools/test_replay.lua.
        local reference = {
            smellyXp = 34494, smellySeconds = 9859.54,
            knoreXp = 20006, knoreSeconds = 5050.22,
            evenMobXp = 214.5126,
        }
        return w, { level = 18, pos = W.Spot(z, 0.5, 0.5), farmReference = reference }, W.Cells("char:1", 1438, 18, 1.1, 12)
    end)

    -- Guide favor: invented favor rows on some quests (one guide in use).
    add("favor", true, function()
        local w = W.World(97)
        local z = W.Zone(w, 1439, "Redcliff", 12000, 0, 27, 29)
        local qs = W.Fill(w, z, { count = 10, hubs = 3, spread = 0.7 })
        local favor = {}
        for i, q in ipairs(qs) do
            local f = (i % 3 == 0) and "one" or ((i % 4 == 0) and "skipped" or nil)
            if f then favor[#favor + 1] = { questId = q.questId, levelBand = "26-30", favor = f } end
        end
        return w, { level = 28, pos = W.Spot(z, 0.5, 0.5) }, W.Cells("char:1", 1439, 28, 1.0, 12), favor
    end)

    -- Quest gap: everything here is three levels too high; a reachable zone has quests at the
    -- character's level and mobs to farm.
    add("quest-gap", false, function()
        local w = W.World(101)
        local z = W.Zone(w, 1440, "Highfen", 12000, 3000, 28, 29)
        local near = W.Zone(w, 1441, "Lowmeadow", 15000, 3000, 23, 25)
        W.Fill(w, z, { count = 8, hubs = 2, lo = 28, hi = 28, types = { "monster", "item" } })
        W.Fill(w, near, { count = 8, hubs = 2, lo = 23, hi = 25 })
        return w, { level = 24, pos = W.Spot(z, 0.5, 0.5) }, W.Cells("char:1", 1440, 24, 1.0, 12)
    end)

    return states
end
