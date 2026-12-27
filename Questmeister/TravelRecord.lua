-- Opt-in travel recorder. Off by default. While a route leg is followed it stores
-- predicted yards and seconds beside the walked path, so an offline script can
-- compare the optimizer with real movement. Samples use a C_Timer ticker.
-- Saved in QUESTMEISTER_DB.travelRecord. /questmeister travelrec
local _, QM = ...

local Rec = {
    TICK = 1,
    MAX_LEGS = 40,
    MAX_SAMPLES = 90,
    MAX_TOTAL = 2400,
    VER = 2,
}

-- Speed-affecting player auras. Spell IDs first; names cover clients that omit the ID.
-- Codes stay short so SavedVariables stay small.
local AURA_BY_ID = {
    [5118] = "cheetah",
    [13159] = "pack",
    [2645] = "wolf",
    [2983] = "sprint",
    [8696] = "sprint",
    [11305] = "sprint",
    [783] = "travel",
    [40120] = "cheetahform",
    [2379] = "potion",
}
local AURA_BY_NAME = {
    ["aspect of the cheetah"] = "cheetah",
    ["aspect of the pack"] = "pack",
    ["ghost wolf"] = "wolf",
    ["sprint"] = "sprint",
    ["travel form"] = "travel",
    ["cheetah form"] = "cheetahform",
    ["swiftness potion"] = "potion",
    ["swiftness"] = "potion",
    ["potion of speed"] = "potion",
    ["speed"] = "potion",
}
QM.TravelRecord = Rec

local ticker
local active
local lastKey
local seq = 0

local function number(v)
    return type(v) == "number" and v == v and math.abs(v) ~= math.huge and v or nil
end

local function public(v)
    if QM.public then
        return QM.public(v)
    end
    return v
end

local function call(fn, ...)
    if type(fn) ~= "function" then
        return nil
    end
    local ok, a, b, c, d = pcall(fn, ...)
    if not ok then
        return nil
    end
    return public(a), public(b), public(c), public(d)
end

local function flag(name)
    local v = call(_G[name])
    if v == nil then
        return nil
    end
    return v and true or false
end

local function now()
    local t = call(GetTime)
    if number(t) then
        return t
    end
    return 0
end

local function clock()
    local t = call(time)
    if number(t) then
        return t
    end
    t = call(GetServerTime)
    if number(t) then
        return t
    end
    return 0
end

local function db()
    if QM.db then
        local ok, store = pcall(QM.db)
        if ok and type(store) == "table" then
            return store
        end
    end
    if type(_G.QUESTMEISTER_DB) ~= "table" then
        _G.QUESTMEISTER_DB = {}
    end
    return _G.QUESTMEISTER_DB
end

local function store()
    local d = db()
    if type(d.travelRecord) ~= "table" then
        d.travelRecord = { on = false, ver = Rec.VER, legs = {}, nextId = 1 }
    end
    local r = d.travelRecord
    if r.on ~= true then
        r.on = false
    end
    r.ver = Rec.VER
    if type(r.legs) ~= "table" then
        r.legs = {}
    end
    r.nextId = tonumber(r.nextId) or 1
    return r
end

function Rec.On()
    return store().on == true
end

local function printLine(msg)
    local nav = QM.NAV
    if nav and nav.P then
        nav.P(msg)
    elseif print then
        print("|cff88ccffQuestmeister|r " .. tostring(msg))
    end
end

local function fillWorld(p)
    if type(p) ~= "table" then
        return nil
    end
    if number(p.wx) and number(p.wy) and p.wi ~= nil then
        return p
    end
    local nav = QM.NAV
    if nav and nav.fillWorld then
        pcall(nav.fillWorld, p)
    elseif QM.ZF and QM.ZF.worldPos and p.map and p.x and p.y then
        local wx, wy, wi = QM.ZF.worldPos(p.map, p.x, p.y)
        p.wx, p.wy, p.wi = wx, wy, wi
    end
    return p
end

local function yardsBetween(a, b)
    local nav = QM.NAV
    if nav and nav.yards then
        local ok, d = pcall(nav.yards, a, b)
        if ok and number(d) then
            return d
        end
    end
    fillWorld(a)
    fillWorld(b)
    if a and b and number(a.wx) and number(b.wx) and a.wi == b.wi then
        local dx, dy = a.wx - b.wx, a.wy - b.wy
        return math.sqrt(dx * dx + dy * dy)
    end
    return nil
end

local function playerHere()
    local nav = QM.NAV
    local here = nav and nav.playerPos and nav.playerPos() or nil
    if not here then
        return nil
    end
    fillWorld(here)
    return here
end

local function zoneText()
    local zone = call(GetRealZoneText) or call(GetZoneText)
    local sub = call(GetSubZoneText)
    if type(zone) ~= "string" then
        zone = nil
    end
    if type(sub) ~= "string" or sub == "" then
        sub = nil
    end
    return zone, sub
end

local function motion()
    local current, run, fly, swim = call(GetUnitSpeed, "player")
    local mounted = flag("IsMounted")
    local flying = flag("IsFlying")
    local swimming = flag("IsSwimming")
    local taxi = false
    local onTaxi = call(UnitOnTaxi, "player")
    if onTaxi then
        taxi = true
    end
    return {
        speed = number(current),
        runSpeed = number(run),
        flySpeed = number(fly),
        swimSpeed = number(swim),
        mounted = mounted,
        flying = flying,
        swimming = swimming,
        taxi = taxi,
    }
end

local function auraCode(name, spellId)
    spellId = number(spellId)
    if spellId and AURA_BY_ID[spellId] then
        return AURA_BY_ID[spellId]
    end
    if type(name) == "string" and name ~= "" then
        return AURA_BY_NAME[string.lower(name)]
    end
    return nil
end

local function addAura(found, name, spellId)
    local code = auraCode(name, spellId)
    if code then
        found[code] = true
    end
end

local function scanAurasCUnit()
    local api = C_UnitAuras
    if type(api) ~= "table" or type(api.GetAuraDataByIndex) ~= "function" then
        return nil
    end
    local found = {}
    for i = 1, 40 do
        local ok, aura = pcall(api.GetAuraDataByIndex, "player", i, "HELPFUL")
        if not ok or type(aura) ~= "table" then
            break
        end
        addAura(found, public(aura.name), public(aura.spellId))
    end
    return found
end

local function scanAurasUtil()
    if type(AuraUtil) ~= "table" or type(AuraUtil.ForEachAura) ~= "function" then
        return nil
    end
    local found = {}
    local ok = pcall(AuraUtil.ForEachAura, "player", "HELPFUL", 40, function(aura)
        if type(aura) == "table" then
            addAura(found, public(aura.name), public(aura.spellId))
        end
        return false
    end)
    if not ok then
        return nil
    end
    return found
end

local function scanAurasUnitBuff()
    if type(UnitBuff) ~= "function" then
        return nil
    end
    local found = {}
    for i = 1, 40 do
        local ok, name, _, _, _, _, _, _, _, _, spellId = pcall(UnitBuff, "player", i)
        if not ok or name == nil then
            break
        end
        addAura(found, public(name), public(spellId))
    end
    return found
end

local function speedAuras()
    local found = scanAurasCUnit() or scanAurasUtil() or scanAurasUnitBuff()
    if not found then
        return "", false
    end
    local codes = {}
    for code in pairs(found) do
        codes[#codes + 1] = code
    end
    table.sort(codes)
    return table.concat(codes, "+"), true
end

local function median(values)
    if #values == 0 then
        return nil
    end
    table.sort(values)
    local mid = math.floor((#values + 1) / 2)
    if #values % 2 == 1 then
        return values[mid]
    end
    return (values[mid] + values[mid + 1]) / 2
end

local function predictedSpeed()
    local engine = QuestmeisterSPF
    if engine and engine.PlanContext and engine.PlanContext.RunSpeed then
        local ok, speed = pcall(engine.PlanContext.RunSpeed)
        if ok and number(speed) and speed > 0 then
            return speed, "planner"
        end
    end
    local TT = QM.TravelTime
    if TT then
        -- TravelTime uses the planner speed when it can, else live run speed, else 7.
        local _, run = call(GetUnitSpeed, "player")
        if number(run) and run > 0 then
            return run, "live"
        end
    end
    return 7, "base"
end

local function pointCopy(p)
    if type(p) ~= "table" then
        return nil
    end
    fillWorld(p)
    return {
        map = number(p.map),
        x = number(p.x),
        y = number(p.y),
        wx = number(p.wx),
        wy = number(p.wy),
        wi = p.wi,
        title = type(p.title) == "string" and p.title or nil,
    }
end

local function sampleCount(r)
    local n = 0
    for i = 1, #r.legs do
        local leg = r.legs[i]
        if type(leg) == "table" and type(leg.samples) == "table" then
            n = n + #leg.samples
        end
    end
    return n
end

local function trimStore(r)
    while #r.legs > Rec.MAX_LEGS do
        table.remove(r.legs, 1)
    end
    while sampleCount(r) > Rec.MAX_TOTAL and #r.legs > 1 do
        table.remove(r.legs, 1)
    end
end

local function thin(samples)
    if #samples <= Rec.MAX_SAMPLES then
        return samples
    end
    local kept = { samples[1] }
    local last = samples[#samples]
    local inner = Rec.MAX_SAMPLES - 2
    if inner < 1 then
        return { samples[1], last }
    end
    local span = #samples - 2
    for i = 1, inner do
        local idx = 1 + math.floor((i * span) / (inner + 1) + 0.5)
        if idx < 2 then
            idx = 2
        elseif idx > #samples - 1 then
            idx = #samples - 1
        end
        local row = samples[idx]
        if kept[#kept] ~= row then
            kept[#kept + 1] = row
        end
    end
    if kept[#kept] ~= last then
        kept[#kept + 1] = last
    end
    return kept
end

local function predictions(here, stop, st)
    local predYards = st and number(st.legYards) or nil
    local how = st and st.how or nil
    local straight = here and stop and yardsBetween(here, stop) or nil
    if not predYards then
        predYards = straight
    end
    local routeYards, routeSecs
    local route = st and st.route
    local nav = QM.NAV
    if route and nav and nav.Route and nav.Route.Left then
        local ok, yd, secs = pcall(nav.Route.Left, route, here)
        if ok then
            routeYards, routeSecs = number(yd), number(secs)
        end
    end
    if not predYards and routeYards then
        predYards = routeYards
    end
    local travelSecs
    local TT = QM.TravelTime
    if TT and TT.Seconds and here and stop then
        local ok, secs = pcall(TT.Seconds, here, stop)
        if ok then
            travelSecs = number(secs)
        end
    end
    local navMinutes
    if nav and nav.minutes and here and stop then
        local ok, mins = pcall(nav.minutes, here, stop)
        if ok then
            navMinutes = number(mins)
        end
    end
    local estimateMinutes, estimateHow
    local estimate = QM.Logic and QM.Logic.Estimate
    if estimate and estimate.Leg and here and stop then
        local a = {
            uiMapId = here.map, x = here.x, y = here.y,
            world = here.wx and { wx = here.wx, wy = here.wy, instance = here.wi } or nil,
        }
        local b = {
            uiMapId = stop.map, x = stop.x, y = stop.y,
            world = stop.wx and { wx = stop.wx, wy = stop.wy, instance = stop.wi } or nil,
        }
        local ok, mins, why = pcall(estimate.Leg, a, b, {})
        if ok then
            estimateMinutes, estimateHow = number(mins), why
        end
    end
    local predSeconds = travelSecs
    if not predSeconds and navMinutes then
        predSeconds = navMinutes * 60
    end
    if not predSeconds and routeSecs then
        predSeconds = routeSecs
    end
    if not predSeconds and predYards then
        predSeconds = predYards / 7
    end
    return {
        yards = predYards,
        seconds = predSeconds,
        how = how,
        straightYards = straight,
        routeYards = routeYards,
        routeSeconds = routeSecs,
        travelSeconds = travelSecs,
        navMinutes = navMinutes,
        estimateMinutes = estimateMinutes,
        estimateHow = estimateHow,
    }
end

local function legKey(st)
    if not st then
        return nil
    end
    local stop = st.stops and st.stops[st.idx or 1]
    return table.concat({
        tostring(st.gen or 0),
        tostring(st.idx or 1),
        tostring(st.how or ""),
        tostring(stop and stop.map or ""),
        string.format("%.4f", tonumber(stop and stop.x) or 0),
        string.format("%.4f", tonumber(stop and stop.y) or 0),
        tostring(stop and stop.verb or ""),
    }, ":")
end

local function captureSample()
    local here = playerHere()
    local zone, sub = zoneText()
    local move = motion()
    local aura, scanned = speedAuras()
    local row = {
        t = now(),
        clock = clock(),
        map = here and here.map or nil,
        x = here and here.x or nil,
        y = here and here.y or nil,
        wx = here and number(here.wx) or nil,
        wy = here and number(here.wy) or nil,
        wi = here and here.wi or nil,
        zone = zone,
        subzone = sub,
        speed = move.speed,
        runSpeed = move.runSpeed,
        flySpeed = move.flySpeed,
        swimSpeed = move.swimSpeed,
        mounted = move.mounted,
        flying = move.flying,
        swimming = move.swimming,
        taxi = move.taxi,
        aura = scanned and aura or nil,
    }
    return row, here
end

local function summarizeLeg(leg)
    local samples = leg.samples or {}
    local n, buffed, mounted, scanned = 0, 0, 0, false
    local speeds = {}
    for i = 1, #samples do
        local s = samples[i]
        n = n + 1
        if s.aura ~= nil then
            scanned = true
            if s.aura ~= "" then
                buffed = buffed + 1
            end
        end
        if s.mounted then
            mounted = mounted + 1
        end
        local spd = number(s.runSpeed) or number(s.speed)
        if spd and spd > 0 then
            speeds[#speeds + 1] = spd
        end
    end
    if n > 0 then
        if scanned then
            leg.buffFrac = buffed / n
            leg.auraScan = true
        end
        leg.mountFrac = mounted / n
    end
    leg.medianSpeed = median(speeds)
end

local function closeActive(outcome)
    if not active then
        return
    end
    local r = store()
    local last = active.samples[#active.samples]
    active.ended = now()
    active.clockEnd = clock()
    active.outcome = outcome or "abandon"
    if last then
        active.endSample = last
    end
    if active.started and active.ended then
        active.elapsed = math.max(0, active.ended - active.started)
    end
    active.samples = thin(active.samples)
    summarizeLeg(active)
    r.legs[#r.legs + 1] = active
    trimStore(r)
    active = nil
end

local function startLeg(st, here)
    local r = store()
    seq = seq + 1
    local stop = st.stops and st.stops[st.idx or 1]
    local startPt = pointCopy(here)
    local target = pointCopy(stop)
    local pred = predictions(here, stop, st)
    local sample = captureSample()
    local predSpeed, predSpeedHow = predictedSpeed()
    active = {
        id = r.nextId,
        seq = seq,
        started = now(),
        clockStart = clock(),
        outcome = "open",
        legType = (stop and stop.verb == "fly") and "flight" or (st.how or "walk"),
        how = st.how,
        verb = stop and stop.verb or nil,
        qid = st.qid,
        idx = st.idx,
        gen = st.gen,
        start = startPt,
        target = target,
        zone = sample.zone,
        subzone = sample.subzone,
        predYards = pred.yards,
        predSeconds = pred.seconds,
        predHow = pred.how,
        straightYards = pred.straightYards,
        routeYards = pred.routeYards,
        routeSeconds = pred.routeSeconds,
        travelSeconds = pred.travelSeconds,
        navMinutes = pred.navMinutes,
        estimateMinutes = pred.estimateMinutes,
        estimateHow = pred.estimateHow,
        predSpeed = predSpeed,
        predSpeedHow = predSpeedHow,
        samples = { sample },
    }
    r.nextId = r.nextId + 1
end

local function appendSample()
    if not active then
        return
    end
    local sample = captureSample()
    active.samples[#active.samples + 1] = sample
    if #active.samples > Rec.MAX_SAMPLES then
        active.samples = thin(active.samples)
    end
end

function Rec.Tick()
    if not Rec.On() then
        return
    end
    local nav = QM.NAV
    local G = nav and nav.G
    local st = G and G.st or nil
    local key = legKey(st)
    if not st then
        if active then
            closeActive("abandon")
        end
        lastKey = nil
        return
    end
    if key ~= lastKey then
        if active then
            local outcome = "skip"
            if st.idx and active.idx and st.idx > active.idx then
                outcome = "arrive"
            elseif st.reached then
                outcome = "arrive"
            end
            closeActive(outcome)
        end
        local here = playerHere()
        startLeg(st, here)
        lastKey = key
        if st.reached then
            closeActive("arrive")
            lastKey = key .. ":reached"
        end
        return
    end
    if st.reached and active then
        appendSample()
        closeActive("arrive")
        lastKey = key .. ":reached"
        return
    end
    if lastKey and lastKey:match(":reached$") then
        return
    end
    appendSample()
end

local function cancelTicker()
    if ticker and ticker.Cancel then
        pcall(ticker.Cancel, ticker)
    end
    ticker = nil
end

local function armTicker()
    cancelTicker()
    if not Rec.On() then
        return
    end
    if C_Timer and C_Timer.NewTicker then
        ticker = C_Timer.NewTicker(Rec.TICK, function()
            pcall(Rec.Tick)
        end)
    end
end

function Rec.Resume()
    if Rec.On() then
        armTicker()
        pcall(Rec.Tick)
    else
        cancelTicker()
    end
end

function Rec.Command(arg)
    arg = tostring(arg or "")
    arg = arg:gsub("^%s+", ""):gsub("%s+$", "")
    local r = store()
    if arg == "" or arg == "status" then
        printLine(string.format(
            "travel recording %s, %d saved leg%s. /questmeister travelrec on | off | clear",
            r.on and "on" or "off", #r.legs, #r.legs == 1 and "" or "s"))
        return
    end
    if arg == "on" then
        r.on = true
        armTicker()
        pcall(Rec.Tick)
        printLine("travel recording on. Follow a route; samples stay in SavedVariables until /reload or logout.")
        return
    end
    if arg == "off" then
        if active then
            closeActive("abandon")
        end
        r.on = false
        cancelTicker()
        lastKey = nil
        printLine("travel recording off, " .. #r.legs .. " saved legs (written at logout or /reload).")
        return
    end
    if arg == "clear" then
        active = nil
        lastKey = nil
        r.legs = {}
        r.nextId = 1
        printLine("travel recording cleared.")
        return
    end
    printLine("unknown travelrec option: " .. arg .. ". Use /questmeister travelrec, travelrec on, travelrec off, or travelrec clear.")
end

-- Test helpers: drive the recorder without the ticker.
function Rec.Active()
    return active
end

function Rec.ResetMemory()
    active = nil
    lastKey = nil
    seq = 0
    cancelTicker()
end

if type(CreateFrame) == "function" then
    local frame = CreateFrame("Frame")
    if frame and frame.RegisterEvent then
        frame:RegisterEvent("ADDON_LOADED")
        frame:RegisterEvent("PLAYER_LOGIN")
        frame:SetScript("OnEvent", function(_, event, name)
            if event == "ADDON_LOADED" and name ~= "Questmeister" then
                return
            end
            Rec.Resume()
        end)
    end
end

return Rec
