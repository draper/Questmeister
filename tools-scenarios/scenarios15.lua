-- Offline optimizer scenarios built from Ed's SavedVariables (read-only copy).
-- Runs Logic.Optimizer.Compute on real character states and prints picks, routes, minutes and XP/min.
-- usage: lua5.1 scenarios.lua [learned|model]   (learned = rate cells rebuilt from Ed's play log)
local REPO = os.getenv("QM_REPO") or "/workspace/tess-optimizer-d9b9b94/repo"
local MODE = "learned"
local LEGMODE = arg[2] or "zf"
-- Zone Feed travel minutes (ZoneFeed.lua ZF.travelMinutes) without the walk cache, which is what the
-- game hands the optimizer as candidate minutes.
local function zfMinutes(a, b)
  if not (a and b and b.uiMapId and b.x and b.y and a.uiMapId and a.x and a.y) then return 8, "guess" end
  if a.world and b.world and a.world.instance ~= b.world.instance then return 22, "other continent" end
  if a.uiMapId == b.uiMapId then
    local dx, dy = b.x - a.x, b.y - a.y
    return 1 + math.sqrt(dx * dx + dy * dy) * 3, "here"
  end
  if a.world and b.world then
    local dx, dy = b.world.wx - a.world.wx, b.world.wy - a.world.wy
    return 0.5 + math.sqrt(dx * dx + dy * dy) / 450, "same continent"
  end
  return 10, "guess"
end
local load = dofile(REPO .. "/tools/layers_load.lua")
local QM = load(REPO)
local L = dofile("/workspace/tess-optimizer-d9b9b94/scripts/sv_load.lua")
local db = L.load("/workspace/tess-optimizer-d9b9b94/sv_dec28/Questmeister.lua")
local Own = QM.Data.Own
local Opt, E, Learn, Eligible, Rules = QM.Logic.Optimizer, QM.Logic.Estimate, QM.Logic.Learn, QM.Logic.Eligible, QM.Logic.Rules
local Favor = QM.Data.GuideFavor

-- world positions from SPF zone bounds (same convention as tools/qm_harness.lua)
local bounds = {}
do
  local src = io.open(REPO .. "/Questmeister/Routing/SPF/Data/Zones.lua"):read("*a")
  for id, map, x0, y0, x1, y1 in src:gmatch("%[(%d+)%]%s*=%s*{%s*[^}]-map%s*=%s*(%d+),%s*minX%s*=%s*(%-?[%d%.]+),%s*minY%s*=%s*(%-?[%d%.]+),%s*maxX%s*=%s*(%-?[%d%.]+),%s*maxY%s*=%s*(%-?[%d%.]+)") do
    bounds[tonumber(id)] = { inst = tonumber(map), minX = tonumber(x0), minY = tonumber(y0), maxX = tonumber(x1), maxY = tonumber(y1) }
  end
end
local function world(m, x, y)
  local b = bounds[m]
  if not b or not x or not y then return nil end
  return { wx = b.maxX - y * (b.maxX - b.minX), wy = b.maxY - x * (b.maxY - b.minY), instance = b.inst }
end
local function stamp(spot)
  if type(spot) == "table" and not spot.world and spot.uiMapId and spot.x and spot.y then spot.world = world(spot.uiMapId, spot.x, spot.y) end
  return spot
end
local function stampFacts(f)
  stamp(f.giver); stamp(f.turnIn)
  for _, o in ipairs(f.objectives or {}) do
    for _, loc in ipairs(o.locations or {}) do stamp(loc) end
    if o.spawnSpacing and o.spawnRef and o.spawnSpacingMap and not o.spawnSpacingYards then
      local a = world(o.spawnSpacingMap, o.spawnRef[1][1], o.spawnRef[1][2])
      local b = world(o.spawnSpacingMap, o.spawnRef[2][1], o.spawnRef[2][2])
      if a and b and a.instance == b.instance then
        local wd = math.sqrt((a.wx - b.wx) ^ 2 + (a.wy - b.wy) ^ 2)
        local md = math.sqrt((o.spawnRef[1][1] - o.spawnRef[2][1]) ^ 2 + (o.spawnRef[1][2] - o.spawnRef[2][2]) ^ 2)
        if md > 0 and wd > 0 then o.spawnSpacingYards = o.spawnSpacing * wd / md end
      end
    end
  end
  -- objective counts guessed from objective text, as Data/Data.lua D.QuestCounts does
  local objs = f.objectives
  if type(objs) == "table" and #objs > 0 then
    local text = f.objectiveLines
    if type(text) == "table" then text = table.concat(text, " ") end
    if type(text) == "string" and text ~= "" then
      text = text:gsub("%b()", " ")
      local nums = {}
      for n in text:gmatch("%d+") do nums[#nums + 1] = tonumber(n) end
      if #nums == #objs then
        for i, o in ipairs(objs) do
          local k = tonumber(o.n) or i
          if nums[i] and (not o.count or o.countGuessed) then o.count = nums[k] or nums[i]; o.countGuessed = true end
        end
      end
    end
  end
  return f
end

local cells = {}
if MODE == "learned" then cells = QM.Data.Rates.List(QM.Data.Rates.FromEvents(db.playLog.events).cells) end

local ALL = Own.AllQuestIds()

local function completedSet(char)
  local s = {}
  for _, id in ipairs(db.playLog.completed[char] or {}) do s[id] = true end
  return s
end

-- Build the optimizer input for a scenario.
local function buildInput(sc)
  Own.playerSide = sc.faction
  Own.Reset()
  local pos = { uiMapId = sc.map, x = sc.x, y = sc.y }
  stamp(pos)
  local log = {}
  for _, q in ipairs(sc.log or {}) do
    local progress = {}
    for k, v in pairs(q.p or {}) do progress[#progress + 1] = { index = k, have = v } end
    log[#log + 1] = { id = q.id, complete = q.done or nil, progress = progress, inLog = true }
  end
  local completed = sc.completed or completedSet(sc.char)
  local inLog = {}
  for _, q in ipairs(log) do inLog[q.id] = true end
  local player = { key = sc.char, level = sc.level, xp = sc.xp or 0, xpMax = E.LEVEL_XP[sc.level], rested = sc.rested or 0,
                   position = pos, questLog = log, completed = completed, abandoned = {}, class = sc.class, talents = nil, at = 0,
                   faction = sc.faction, race = sc.race }
  -- candidates: every quest the rules and eligibility allow, nearest FACTS by straight-line leg
  local cands = {}
  local state = { level = sc.level, completed = completed, inLog = inLog, bags = {} }
  local pinfo = { level = sc.level, completed = completed, faction = sc.faction, race = sc.race, class = sc.class }
  local factsById = {}
  for _, id in ipairs(ALL) do
    local f = Own.Facts(id)
    if f then
      stampFacts(f)
      factsById[id] = f
      local keep = Rules.Check(f, state, Rules.defaults) and true or false
      if keep and not inLog[id] then
        keep = Eligible.Check({ id = id, minLevel = f.requiredLevel, faction = f.faction, races = f.races, classes = f.classes,
                                available = f.available, prereqsAll = f.prereqsAll, prereqsAny = f.prereqsAny }, pinfo, { inLog = false }) and true or false
      end
      if keep then
        local target = inLog[id] and pos or f.giver
        local m, how = E.Leg(pos, target, nil)
        if LEGMODE == "zf" and target and not inLog[id] then
          m, how = zfMinutes(pos, target)
        end
        cands[#cands + 1] = { questId = id, minutes = inLog[id] and 0 or m, how = how, uiMapId = f.giver and f.giver.uiMapId }
      end
    end
  end
  table.sort(cands, function(a, b) return (a.minutes or 99) < (b.minutes or 99) or ((a.minutes or 99) == (b.minutes or 99) and a.questId < b.questId) end)
  while #cands > Opt.FACTS do cands[#cands] = nil end
  local ids, want, facts = {}, {}, {}
  local function want1(id) if id and not want[id] then want[id] = true; ids[#ids + 1] = id end end
  for _, q in ipairs(log) do want1(q.id) end
  for _, c in ipairs(cands) do want1(c.questId) end
  for _, id in ipairs(ids) do if factsById[id] then facts[#facts + 1] = factsById[id] end end
  local more = {}
  for _, f in ipairs(facts) do for _, u in ipairs(f.unlocks or {}) do if not want[u] then want[u] = true; more[#more + 1] = u end end end
  for _, id in ipairs(more) do local f = factsById[id] or Own.Facts(id); if f then stampFacts(f); facts[#facts + 1] = f end end
  local favorIds = {}
  for _, id in ipairs(ids) do favorIds[#favorIds + 1] = id end
  for _, id in ipairs(more) do favorIds[#favorIds + 1] = id end
  local favor = Favor.Select(favorIds, sc.level)
  local source = Favor.source
  if source == "public" and #Favor.rows > 0 then source = "public-rows" end
  return { player = player, candidates = cands, facts = facts, cells = cells, favor = favor, favorSource = source,
           uiMapId = sc.map, rules = nil, now = 0 }, factsById
end

local function fmt(x, d) if type(x) ~= "number" then return "-" end return string.format("%." .. (d or 1) .. "f", x) end

local function describe(sc)
  local input, factsById = buildInput(sc)
  local t0 = os.clock()
  local plan = Opt.Compute(input)
  local ms = (os.clock() - t0) * 1000
  print(string.format("\n#### %s  [%s cells]  (%.0f ms)", sc.name, MODE, ms))
  print(string.format("  %s level %d %s, map %d (%.3f, %.3f), log %d quests, completed %d", sc.char, sc.level, sc.faction, sc.map, sc.x, sc.y, #(sc.log or {}), (function() local n = 0 for _ in pairs(input.player.completed) do n = n + 1 end return n end)()))
  print(string.format("  plan: XP %s over %s min = %s XP/min (%s XP/hr); farming baseline %s XP/min; farmTop=%s dry=%s; scored %d; picks %d; bundles %d",
    fmt(plan.xp, 0), fmt(plan.minutes), fmt(plan.xpPerMin, 0), fmt(plan.xpPerMin * 60, 0), fmt(plan.baselineXpPerMin, 0), tostring(plan.farmTop), tostring(plan.dry),
    plan.scoredCount or -1, #plan.picks, #plan.bundles))
  for bi, b in ipairs(plan.bundles) do
    if bi <= 3 then
      local ids = {}
      for _, id in ipairs(b.questIds or {}) do
        local f = factsById[id]
        ids[#ids + 1] = string.format("%d:%s[%s]", id, f and tostring(f.name):sub(1, 28) or "?", f and tostring(f.faction) or "?")
      end
      print(string.format("  bundle %d: XP %s, %s min, %s XP/min | %s", bi, fmt(b.xp, 0), fmt(b.minutes), fmt(b.xpPerMin, 0), table.concat(ids, "; ")))
      if bi == 1 then
        for si, st in ipairs(b.stops or {}) do
          local loc = st.location or {}
          print(string.format("      stop %d %-7s q=%-6s map %-5s (%.3f, %.3f) leg %s min", si, tostring(st.kind or st.type or "?"), tostring(st.questId), tostring(loc.uiMapId), loc.x or -1, loc.y or -1, fmt(st.legMinutes)))
        end
        for _, m in ipairs(b.members or {}) do
          local mm, xx = m.minutes or {}, m.xp or {}
          print(string.format("      member %-6s %-28s xp %-6s | obj %s travel %s stops %s risk %s total %s | %s XP/min | %s",
            tostring(m.questId), tostring(m.name):sub(1, 28), fmt(xx.total, 0), fmt(mm.objective), fmt(mm.travelShare), fmt(mm.turnin), fmt(mm.risk, 2), fmt(mm.total), fmt(m.xpPerMin, 0),
            table.concat(m.confidence and m.confidence.why or {}, ", ")))
        end
      end
    end
  end
  local steps = {}
  for i, st in ipairs(plan.steps or {}) do if i <= 8 then steps[#steps + 1] = tostring(st.kind or st.action or "?") .. ":" .. tostring(st.questId) end end
  print("  steps: " .. table.concat(steps, " > "))
  -- faction check on picks
  local leaks = {}
  for _, b in ipairs(plan.picks) do
    for _, id in ipairs(b.questIds or {}) do
      local f = factsById[id]
      if f and f.faction and f.faction ~= "AH" and f.faction ~= sc.faction then leaks[#leaks + 1] = id .. "(" .. f.faction .. ")" end
    end
  end
  print("  faction leaks in picks: " .. (#leaks == 0 and "none" or table.concat(leaks, " ")))
  return plan, input, factsById
end



-- ---------- scenario list ----------
local ev = db.playLog.events
local function loginAt(char, md, hm)
  for _, e in ipairs(ev) do
    if e.type == "login" and e.char == char and os.date("%m-%d %H:%M", e.t) == md .. " " .. hm then return e end
  end
  error("login not found " .. char .. " " .. md .. " " .. hm)
end
local function posIn(char, md, hm, map)
  local lg = loginAt(char, md, hm)
  local started = false
  for _, e in ipairs(ev) do
    if e == lg then started = true end
    if started and e.char == char then
      if e.type == "logout" and e ~= lg then break end
      if e.type == "pos" and e.uiMapId == map then return e.x, e.y end
    end
  end
  if lg.uiMapId == map then return lg.x, lg.y end
  error("no position on map " .. map)
end
-- Races from Ed's saved data (GrokbotConnect.lua character records): Knore Dwarf, Smelly Human, Prissy Skyborne, Luthur Human.
local meta = {
  ["Knore-"] = { class = "SHAMAN", faction = "A", race = "Dwarf" },
  ["Smelly-"] = { class = "HUNTER", faction = "A", race = "Human" },
  ["Prissy-"] = { class = "MAGE", faction = "A", race = "Skyborne" },
  ["Luthur-"] = { class = "PRIEST", faction = "A", race = "Human" },
}
local function fromLogin(name, char, md, hm, map, note)
  local lg = loginAt(char, md, hm)
  local x, y = posIn(char, md, hm, map)
  return { name = name, char = char, level = lg.level, xp = lg.xpNow, map = map, x = x, y = y, log = lg.quests,
           class = meta[char].class, faction = meta[char].faction, race = meta[char].race, note = note, login = md .. " " .. hm, loginEvent = lg }
end

local function logState(sc, id)
  for _, q in ipairs(sc.log or {}) do
    if q.id == id then
      local p = {}
      if type(q.p) == "table" then for k, v in pairs(q.p) do p[#p+1] = tostring(k) .. "=" .. tostring(v) end end
      table.sort(p)
      return (q.done and "complete" or "open") .. ( #p > 0 and (" " .. table.concat(p, ",")) or "" )
    end
  end
  return "not in log"
end

local function textKind(f)
  local lines = f and f.objectiveLines
  if type(lines) == "table" then lines = table.concat(lines, " ") end
  if type(lines) ~= "string" then return "?" end
  local low = lines:lower()
  local kill = low:find("kill") or low:find("slay") or low:find("defeat")
  local loot = low:find("collect") or low:find("bring") or low:find("gather")
  if kill and loot then return "kill+collect" end
  if kill then return "kill" end
  if loot then return "collect" end
  return "other"
end

local function fmt(x, d) if type(x) ~= "number" then return "-" end return string.format("%." .. (d or 1) .. "f", x) end

local function report(sc)
  local input, factsById = buildInput(sc)
  local plan = Opt.Compute(input)
  local b = plan.bundles[1]
  print(string.format("\n#### %s", sc.name))
  print(string.format("  %s level %d %s race %s, map %d (%.3f, %.3f), login %s, log %d", sc.char, sc.level, sc.faction, tostring(sc.race), sc.map, sc.x, sc.y, tostring(sc.login), #(sc.log or {})))
  print(string.format("  plan XP %s over %s min = %s XP/min; baseline %s; farmTop=%s; picks %d", fmt(plan.xp,0), fmt(plan.minutes), fmt(plan.xpPerMin,0), fmt(plan.baselineXpPerMin,0), tostring(plan.farmTop), #plan.picks))
  if not b then print("  no bundle"); return end
  local bd = b.breakdown or {}
  print(string.format("  top bundle: XP %s (quest %s, mob %s, chain %s) | minutes %s = travel %s + objective %s + stops %s + risk %s | wait %s | XP/min %s",
    fmt(b.xp,0), fmt(bd.questXp,0), fmt(bd.mobXp,0), fmt(bd.chainXp,0), fmt(b.minutes), fmt(bd.travelMin), fmt(bd.objectiveMin), fmt(bd.turninMin), fmt(bd.riskMin,2), fmt(bd.waitMin), fmt(b.xpPerMin,0)))
  local ids = {}
  for _, id in ipairs(b.questIds or {}) do
    local f = factsById[id]
    ids[#ids+1] = string.format("%d %s [%s] %s %s", id, f and tostring(f.name) or "?", f and tostring(f.faction) or "?", logState(sc, id), textKind(f))
  end
  print("  quests: " .. table.concat(ids, " ; "))
  for si, st in ipairs(b.stops or {}) do
    local loc = st.location or {}
    local qids = {}
    for _, q in ipairs(st.questIds or {}) do qids[#qids+1] = tostring(q) end
    print(string.format("    stop %d %-7s quests %-16s map %-5s (%.3f, %.3f) leg %s min stop %s min", si, tostring(st.type or st.kind), table.concat(qids, ","), tostring(loc.uiMapId), loc.x or -1, loc.y or -1, fmt(st.legMinutes), fmt(st.minutes)))
  end
  for _, m in ipairs(b.members or {}) do
    local mm = m.minutes or {}
    print(string.format("    member %-6s obj %s travel %s stops %s risk %s total %s | %s", tostring(m.questId), fmt(mm.objective), fmt(mm.travelShare), fmt(mm.turnin), fmt(mm.risk,2), fmt(mm.total), table.concat(m.confidence and m.confidence.why or {}, ", ")))
  end
  -- other bundles, to find open kill/loot picks
  for bi = 2, math.min(5, #plan.bundles) do
    local bb = plan.bundles[bi]
    local q = {}
    for _, id in ipairs(bb.questIds or {}) do
      local f = factsById[id]
      q[#q+1] = string.format("%d:%s[%s,%s]", id, f and tostring(f.name):sub(1,24) or "?", logState(sc, id), textKind(f))
    end
    local bd2 = bb.breakdown or {}
    print(string.format("  bundle %d: %s XP/min, %s min, travel %s obj %s | %s", bi, fmt(bb.xpPerMin,0), fmt(bb.minutes), fmt(bd2.travelMin), fmt(bd2.objectiveMin), table.concat(q, "; ")))
  end
end

local which = arg[1] or "fixed"
if which == "fixed" then
  local scen = {
    fromLogin("S01 town: Luthur in Stormwind", "Luthur-", "12-28", "12:16", 1453),
    fromLogin("S02 town: Smelly in Stormwind", "Smelly-", "12-28", "14:07", 1453),
    fromLogin("S03 open zone: Smelly in Desolace", "Smelly-", "12-27", "15:45", 1443),
    fromLogin("S04 open zone: Knore in Desolace", "Knore-", "12-28", "06:58", 1443),
    fromLogin("S05 cross-continent: Prissy in the Barrens", "Prissy-", "12-28", "14:03", 1413),
    fromLogin("S06 multi-quest: Knore in Arathi", "Knore-", "12-27", "22:31", 1417),
    fromLogin("S07 zone border: Knore in northern Wetlands", "Knore-", "12-27", "22:10", 1437),
    fromLogin("S08 town: Knore in Stormwind", "Knore-", "12-27", "22:22", 1453),
    fromLogin("S09 town: Prissy in Stormwind", "Prissy-", "12-26", "21:24", 1453),
  }
  scen[#scen+1] = { name = "S10 Horde synthetic Barrens", char = "HordeSynth-", level = 20, xp = 0, map = 1413, x = 0.515, y = 0.305, log = {}, completed = {}, class = "SHAMAN", faction = "H", race = "Orc" }
  scen[#scen+1] = { name = "S11 Horde synthetic Durotar", char = "HordeSynth-", level = 12, xp = 0, map = 1411, x = 0.52, y = 0.42, log = {}, completed = {}, class = "HUNTER", faction = "H", race = "Troll" }
  scen[#scen+1] = { name = "S12 Alliance synthetic Barrens", char = "AllianceSynth-", level = 20, xp = 0, map = 1413, x = 0.515, y = 0.305, log = {}, completed = {}, class = "SHAMAN", faction = "A", race = "Human" }
  scen[#scen+1] = fromLogin("S13 open loot partial: Luthur", "Luthur-", "12-27", "13:12", 1453)
  scen[#scen+1] = fromLogin("S14 in-log open kill: Smelly", "Smelly-", "12-26", "19:32", 1453)
  scen[#scen+1] = fromLogin("S15 in-log open kill: Luthur People's Militia", "Luthur-", "12-28", "12:16", 1453)
  for _, sc in ipairs(scen) do report(sc) end
  if which == "fixed" then
    local function dump(sc, ids)
      local input = buildInput(sc)
      local ctx = Opt.Context(input)
      local spots = Opt.FarmSpots(input, ctx)
      local base, spot, here = Opt.Baseline(spots, ctx)
      print(string.format("\nDIAG %s farmSpots %d baseline %.1f spot %s here %s", sc.name, #spots, base, spot and tostring(spot.target) or "fallback", tostring(here)))
      local byId = {}
      for _, f in ipairs(input.facts) do byId[f.questId] = f end
      for _, id in ipairs(ids) do
        local f = byId[id] or Own.Facts(id)
        local items, formula, why = E.Work(f, ctx)
        local q = E.Quest(f, ctx)
        local bd = q.breakdown or {}
        print(string.format("  quest %d %s objs %d formulaMin %s questXP %s mobShare %s objMin %s", id, tostring(f.name), #(f.objectives or {}), tostring(formula), tostring(bd.questXp or q.xp), tostring(q.xp and q.xp.mobShare), tostring(q.minutes and q.minutes.objective)))
        for _, o in ipairs(f.objectives or {}) do
          print(string.format("    obj n=%s type=%s count=%s mob=%s/%s targets=%s spawn=%s", tostring(o.n), tostring(o.type), tostring(o.count), tostring(o.mobLevelMin), tostring(o.mobLevelMax), o.targetIds and tostring(#o.targetIds) or "nil", tostring(o.spawnCount)))
        end
        for _, it in ipairs(items) do
          print(string.format("    item obj %s type %s need %s kills %s actions %s sec %s rate %.2f tier %s mobLevel %s", tostring(it.objNo), tostring(it.type), tostring(it.need), tostring(it.kills), tostring(it.actions), tostring(it.seconds), it.rate and it.rate.value or -1, it.rate and tostring(it.rate.tier) or "?", tostring(it.mobLevel)))
        end
      end
    end
    dump(scen[9], {226})
    dump(scen[13], {97284, 1012, 1387, 335})
    dump(scen[14], {12})
    dump(scen[6], {96264, 691})
  end
else
  -- scan every login of Ed's four characters, using a zone position from that session
  local maps = { [1413]=true, [1417]=true, [1424]=true, [1433]=true, [1437]=true, [1443]=true, [1453]=true, [1455]=true, [1439]=true, [1442]=true, [1426]=true, [1429]=true, [1431]=true, [1434]=true }
  local seen = {}
  for _, e in ipairs(ev) do
    if e.type == "login" and meta[e.char] and e.quests then
      local md = os.date("%m-%d", e.t)
      local hm = os.date("%H:%M", e.t)
      local key = e.char .. md .. hm
      if not seen[key] then
        seen[key] = true
        local map, x, y
        local started = false
        for _, p in ipairs(ev) do
          if p == e then started = true end
          if started and p.char == e.char then
            if p.type == "logout" and p ~= e then break end
            if p.type == "pos" and maps[p.uiMapId] then map, x, y = p.uiMapId, p.x, p.y; break end
          end
        end
        if map then
          local sc = fromLogin(string.format("SCAN %s %s %s map %d", e.char, md, hm, map), e.char, md, hm, map)
          report(sc)
        end
      end
    end
  end
end
