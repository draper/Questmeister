-- Builds invented quest worlds and start states for the optimizer tests and the replay. Plain Lua 5.1.
-- Everything here is made up for testing: places, quests, mobs and the favor rows are invented
-- numbers, not game data and not guide data.
-- Usage: local W = dofile(REPO .. "/tools/optimizer_world.lua")

local W = {}

-- A small deterministic random source (LCG), so every run builds the same world.
function W.Rng(seed)
    local s = seed or 1
    local r = {}
    function r.next()
        s = (s * 1103515245 + 12345) % 2147483648
        return s / 2147483648
    end
    function r.int(a, b) return a + math.floor(r.next() * (b - a + 1)) end
    function r.pick(list) return list[r.int(1, #list)] end
    return r
end

-- Zones are 3000 x 3000 yards on one continent (instance 0).
W.ZONE_YARDS = 3000

function W.World(seed)
    return { rng = W.Rng(seed), zones = {}, quests = {}, byId = {}, nextQuest = 1000, nextMob = 5000, nextNpc = 9000 }
end

function W.Zone(world, uiMapId, name, ox, oy, lo, hi)
    local z = { uiMapId = uiMapId, name = name, ox = ox, oy = oy, lo = lo, hi = hi }
    world.zones[uiMapId] = z
    return z
end

-- A place in a zone at map fractions fx, fy.
function W.Spot(zone, fx, fy, actor)
    return { uiMapId = zone.uiMapId, x = fx, y = fy, actor = actor,
             world = { wx = zone.ox + fx * W.ZONE_YARDS, wy = zone.oy + fy * W.ZONE_YARDS, instance = 0 } }
end

function W.Npc(world, zone, fx, fy)
    world.nextNpc = world.nextNpc + 1
    return W.Spot(zone, fx, fy, "npc:" .. world.nextNpc)
end

-- A quest. spec = { name, level, req, xp, giver, turnIn, objectives = { { type, count, level, elite,
-- spawns, site, dropRate, trueDrop, mob } }, unlocks, prereqsAll, prereqsAny, exclusive, tag }.
function W.Quest(world, spec)
    world.nextQuest = world.nextQuest + 1
    local id = spec.id or world.nextQuest
    local f = {
        questId = id, name = spec.name or ("Quest " .. id), level = spec.level, requiredLevel = spec.req or math.max(1, spec.level - 4),
        xp = spec.xp, giver = spec.giver, turnIn = spec.turnIn or spec.giver, objectives = {},
        prereqsAll = spec.prereqsAll, prereqsAny = spec.prereqsAny, exclusive = spec.exclusive,
        unlocks = spec.unlocks, tag = spec.tag, faction = "AH",
    }
    for i, o in ipairs(spec.objectives or {}) do
        local mob = o.mob
        if not mob and o.type ~= "object" then
            world.nextMob = world.nextMob + 1
            mob = world.nextMob
        end
        local obj = { questId = id, n = i, type = o.type, count = o.count, text = o.text,
                      targetIds = { (o.type == "object" and "obj:" or "npc:") .. (mob or (id * 10 + i)) },
                      spawnCount = o.spawns, locations = o.site and { o.site } or nil,
                      dropRate = o.dropRate, trueDrop = o.trueDrop or o.dropRate }
        if o.type ~= "object" then
            obj.mobLevelMin, obj.mobLevelMax, obj.elite = o.level or spec.level, (o.level or spec.level) + 1, o.elite == true
        end
        f.objectives[i] = obj
    end
    world.quests[#world.quests + 1] = f
    world.byId[id] = f
    return f
end

-- Classic-like base XP for a quest level (an invented curve close to real ones).
function W.QuestXp(level) return math.floor((40 + level * level * 2.6) * 1.5 / 5) * 5 end

-- A zone full of quests around hubs: n quests, each with 1-2 objectives at sites near a hub.
function W.Fill(world, zone, opts)
    local r = world.rng
    local hubs = {}
    for i = 1, opts.hubs or 2 do hubs[i] = { npc = W.Npc(world, zone, r.next() * 0.6 + 0.2, r.next() * 0.6 + 0.2), list = {} } end
    local made = {}
    for _ = 1, opts.count or 8 do
        local hub = r.pick(hubs)
        local level = r.int(opts.lo or zone.lo, opts.hi or zone.hi)
        local objectives = {}
        for k = 1, r.int(1, opts.maxObjectives or 2) do
            local fx = math.max(0.02, math.min(0.98, hub.npc.x + (r.next() - 0.5) * (opts.spread or 0.5)))
            local fy = math.max(0.02, math.min(0.98, hub.npc.y + (r.next() - 0.5) * (opts.spread or 0.5)))
            local site = W.Spot(zone, fx, fy)
            local typ = r.pick(opts.types or { "monster", "monster", "item", "object" })
            local o = { type = typ, site = site, level = level + r.int(-1, 1), spawns = r.int(opts.spawnLo or 8, opts.spawnHi or 20) }
            if typ == "monster" then o.count = r.int(6, 12)
            elseif typ == "item" then
                o.count = r.int(5, 10)
                o.trueDrop = ({ 0.3, 0.45, 0.6, 0.8 })[r.int(1, 4)]
                if r.next() < (opts.dropKnown or 0.5) then o.dropRate = o.trueDrop end
            else o.count = r.int(4, 8) end
            objectives[k] = o
        end
        local turn = r.next() < 0.7 and hub.npc or r.pick(hubs).npc
        local q = W.Quest(world, { level = level, xp = W.QuestXp(level), giver = hub.npc, turnIn = turn, objectives = objectives })
        made[#made + 1] = q
    end
    return made, hubs
end

-- Shares a mob between two quests: q2's first objective takes q1's first target (kill + item).
function W.Share(q1, q2)
    local a, b = q1.objectives[1], q2.objectives[1]
    if not (a and b) or a.type == "object" or b.type == "object" then return end
    b.targetIds = { a.targetIds[1] }
    b.mobLevelMin, b.mobLevelMax, b.elite = a.mobLevelMin, a.mobLevelMax, a.elite
    b.locations = a.locations
    b.spawnCount = a.spawnCount
end

-- Calibration cells "from other sessions": objective and kill cells at factor f of the model.
function W.Cells(char, uiMapId, level, f, n)
    local Lr = W.Learn
    local cells = {}
    local band = Lr.Band(level)
    local function add(key, mean, count)
        cells[#cells + 1] = { key = key, n = count, mean = mean, m2 = mean * mean * 0.04 * (count - 1) }
    end
    for gap = -3, 3 do
        add(Lr.KillKey(gap, false), Lr.ModelKillSeconds(gap, false) * f, n)
    end
    local function typed(objType, mean)
        add(table.concat({ "objective", char, tostring(uiMapId), band, "0/31/20", objType }, ":"), mean, n)
    end
    typed("monster", Lr.ModelKillSeconds(0, false) * f) -- full-cycle kill prior, walk and search included
    typed("object", Lr.MODEL_ACTION.object * f)
    return cells
end

-- A PlayerState for a start state.
function W.Player(state)
    local log = {}
    for _, q in ipairs(state.log or {}) do
        local progress = {}
        for i, h in ipairs(q.have or {}) do progress[i] = { have = h } end
        log[#log + 1] = { id = q.id, complete = q.complete or nil, progress = progress, inLog = true }
    end
    local done = {}
    for _, id in ipairs(state.completed or {}) do done[id] = true end
    local E = W.Estimate
    return { key = "char:1", level = state.level, xp = state.xp or 0, xpMax = E.LEVEL_XP[state.level],
             rested = state.rested or 0, position = state.pos, questLog = log, completed = done, abandoned = state.abandoned or {},
             talents = "0/31/20", class = "SHAMAN", at = 0 }
end

-- Attaches the engine tables (call once after loading the layers).
function W.Attach(QM)
    W.Learn, W.Estimate, W.QM = QM.Logic.Learn, QM.Logic.Estimate, QM
end

return W
