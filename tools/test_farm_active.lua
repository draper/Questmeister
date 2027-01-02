-- Farming active fraction: session merging, quest boundaries, stored totals, and FarmRate.
-- Usage: lua5.1 tools/test_farm_active.lua [repo]

local REPO = arg[1] or "."
local passed, failed = 0, 0
local function ok(cond, name)
    if cond then passed = passed + 1 io.write("PASS ", name, "\n")
    else failed = failed + 1 io.write("FAIL ", name, "\n") end
end
local function near(a, b, eps)
    return type(a) == "number" and type(b) == "number" and math.abs(a - b) <= (eps or 1e-6)
end

local QM = dofile(REPO .. "/tools/layers_load.lua")(REPO)
local R, H = QM.Data.Rates, QM.Data.History
local E, Lr = QM.Logic.Estimate, QM.Logic.Learn

local function kill(t, char, map)
    return { t = t, type = "kill", char = char or "A", uiMapId = map or 1, level = 30, mobLevel = 29, rank = "normal" }
end

-- 21 kills, 48 s apart: span 20 * 48 = 960 s, one chain, so the raw fraction is 1.
local function run(events, char, start, n, step)
    local t = start
    for _ = 1, n do
        events[#events + 1] = kill(t, char)
        t = t + step
    end
    return t - step
end

do
    local ev = {}
    local last = run(ev, "A", 0, 21, 48)
    ev[#ev + 1] = { t = last + 10, type = "logout", char = "A" }
    local st = R.FromEvents(ev)
    local c = st.cells["farmactive:A"]
    ok(c and c.sessions == 1 and near(c.chain, 960) and near(c.span, 960),
        "a continuous farming session stores chain time equal to its span")
    local shr, n, raw = Lr.ActiveFraction(R.List(st.cells), "A")
    local expect = (1 * 1 + 12 * Lr.ACTIVE_PRIOR) / 13
    ok(n == 1 and near(raw, 1) and near(shr, expect),
        "one qualifying session shrinks toward the pooled prior by 1/(1+12)")
end

do
    -- Two chains separated by 5 minutes stay one session. The gap is not chain time.
    local ev = {}
    local last = run(ev, "A", 0, 11, 48)          -- chain 0..480
    last = run(ev, "A", last + 300, 11, 48)       -- chain starts 300 s after previous end
    ev[#ev + 1] = { t = last + 5, type = "turnin", char = "A" }
    local st = R.FromEvents(ev)
    local c = st.cells["farmactive:A"]
    local span = (480) + 300 + 480
    ok(c and c.sessions == 1 and near(c.chain, 960) and near(c.span, span),
        "chains interrupted by up to 10 minutes merge into one farming session")
    ok(c and near(c.chain / c.span, 960 / span), "active fraction is chain time divided by merged session time")
end

do
    -- An 11 minute gap starts a new session. Neither half reaches 20 kills, so nothing is stored.
    local ev = {}
    local last = run(ev, "A", 0, 11, 90)
    run(ev, "A", last + 660, 11, 90)
    ev[#ev + 1] = { t = last + 660 + 11 * 90, type = "logout", char = "A" }
    local st = R.FromEvents(ev)
    ok(st.cells["farmactive:A"] == nil, "an interruption longer than 10 minutes ends the farming session")
end

do
    local ev = {}
    local last = run(ev, "A", 0, 21, 48)
    ev[#ev + 1] = { t = last + 5, type = "accept", char = "A" }
    local st = R.FromEvents(ev)
    ok(st.cells["farmactive:A"] and st.cells["farmactive:A"].sessions == 1,
        "a quest accept ends a farming session and counts it when it qualifies")
end

do
    local ev = {}
    run(ev, "A", 0, 21, 30) -- span 600 s, under 15 minutes
    ev[#ev + 1] = { t = 700, type = "logout", char = "A" }
    local st = R.FromEvents(ev)
    ok(st.cells["farmactive:A"] == nil, "a farming session shorter than 15 minutes is not counted")
end

do
    local ev = {}
    local last = run(ev, "A", 0, 19, 60) -- 18 minutes, 19 kills
    ev[#ev + 1] = { t = last + 5, type = "logout", char = "A" }
    local st = R.FromEvents(ev)
    ok(st.cells["farmactive:A"] == nil, "a farming session with fewer than 20 kills is not counted")
end

do
    local ev = {}
    run(ev, "A", 0, 21, 48)
    local st = R.FromEvents(ev)
    ok(st.cells["farmactive:A"] == nil, "an unfinished farming session is not counted until it ends")
end

do
    local shr, n, raw = Lr.ActiveFraction({}, "Nobody")
    ok(near(shr, Lr.ACTIVE_PRIOR) and n == 0 and raw == nil, "a character with no farming sessions uses the pooled prior")
    ok(near(Lr.ActiveFraction({}, nil), Lr.ACTIVE_PRIOR), "with no character the pooled prior is used")
    local cells = { ["farmactive:A"] = { key = "farmactive:A", sessions = 3, chain = 80, span = 100 } }
    local s, nn, rr = Lr.ActiveFraction(cells, "A")
    local expect = (3 * 0.8 + 12 * Lr.ACTIVE_PRIOR) / 15
    ok(nn == 3 and near(rr, 0.8) and near(s, expect), "per-character fraction shrinks by n/(n+12)")
    local listed = Lr.ActiveFraction({ { key = "farmactive:A", sessions = 3, chain = 80, span = 100 } }, "A")
    ok(near(listed, expect), "the stored farming total is read from a cell list as well as a cell map")
end

do
    local bad = {
        { sessions = -1, chain = 10, span = 20 },
        { sessions = 0 / 0, chain = 10, span = 20 },
        { sessions = 2, chain = 30, span = 20 },
        { sessions = 2, chain = "x", span = 20 },
        { sessions = 2, chain = 10, span = 0 },
    }
    local allIgnored = true
    for _, c in ipairs(bad) do
        c.key = "farmactive:A"
        local st = R.FromEvents({}, { ["farmactive:A"] = c })
        if st.cells["farmactive:A"] ~= nil then allIgnored = false end
        if not near(Lr.ActiveFraction({ ["farmactive:A"] = c }, "A"), Lr.ACTIVE_PRIOR) then allIgnored = false end
    end
    ok(allIgnored, "corrupt stored farming totals are ignored and the pooled prior is used")
end

do
    local ev = {}
    local last = run(ev, "A", 0, 21, 48)
    ev[#ev + 1] = { t = last + 5, type = "logout", char = "A" }
    -- second session later, left open across the compaction boundary
    run(ev, "A", last + 100, 8, 48)
    local direct = R.FromEvents(ev)
    local store = H.Attach({ events = {} })
    for _, e in ipairs(ev) do store.events[#store.events + 1] = e end
    H.Compact(store, #store.events - 3, R)
    local rebuilt = R.FromEvents(store.events, store.archivedCells, store.compactCarry)
    local a, b = direct.cells["farmactive:A"], rebuilt.cells["farmactive:A"]
    ok(a and b and a.sessions == b.sessions and near(a.chain, b.chain) and near(a.span, b.span),
        "history compaction keeps stored farming totals")
    -- finish the open session after compaction and compare with the uncompacted log
    local tail = {}
    local t = ev[#ev].t
    for _ = 1, 14 do
        t = t + 48
        tail[#tail + 1] = kill(t, "A")
    end
    tail[#tail + 1] = { t = t + 5, type = "logout", char = "A" }
    local full = {}
    for _, e in ipairs(ev) do full[#full + 1] = e end
    for _, e in ipairs(tail) do full[#full + 1] = e end
    local direct2 = R.FromEvents(full)
    for _, e in ipairs(tail) do store.events[#store.events + 1] = e end
    local rebuilt2 = R.FromEvents(store.events, store.archivedCells, store.compactCarry)
    local c, d = direct2.cells["farmactive:A"], rebuilt2.cells["farmactive:A"]
    ok(c and d and c.sessions == 2 and d.sessions == c.sessions and near(c.chain, d.chain) and near(c.span, d.span),
        "a farming session split by compaction continues and is counted once")
end

do
    local store = H.Attach({ events = {} })
    store.compactCarry = { farmOpen = { A = { chains = { { first = "bad" } }, kills = 4 } } }
    store.archivedCells = { ["farmactive:A"] = { sessions = 1, chain = 10, span = 20 } }
    store.events = { kill(100, "A") }
    local n = H.Compact(store, 1, R)
    ok(n == 1, "compaction ignores a corrupt open farming session instead of failing")
end

do
    local cells = {}
    local per = E.MobXp(29, 30, false)
    local rate, k = E.FarmRate(29, false, { level = 30, cells = cells, rested = 0 })
    local model = k.value
    ok(near(rate, per / (model / Lr.ACTIVE_PRIOR) * 60, 1e-6),
        "no-data FarmRate divides the full-cycle kill time by the pooled active fraction")
    local withChar = E.FarmRate(29, false, { level = 30, cells = {
        ["farmactive:A"] = { key = "farmactive:A", sessions = 3, chain = 50, span = 100 },
    }, rested = 0, who = { char = "A" } })
    local frac = (3 * 0.5 + 12 * Lr.ACTIVE_PRIOR) / 15
    ok(near(withChar, per / (model / frac) * 60, 1e-6),
        "FarmRate uses the character's shrunk active fraction")
    ok(near(E.WAIT_SHARE, 0.1), "quest objective time keeps WAIT_SHARE")
end

do
    local function session()
        local ev = {}
        local last = run(ev, "A", 0, 21, 48)
        ev[#ev + 1] = { t = last + 5, type = "turnin", char = "A" }
        return ev
    end
    local function priorOnly(st)
        local f, n = Lr.ActiveFraction(st.cells, "A")
        return st.cells["farmactive:A"] == nil and next(st.farmOpen) == nil and n == 0 and near(f, Lr.ACTIVE_PRIOR)
    end
    local store = H.Attach({
        version = 2, archivedCount = 500, events = session(),
        archivedCells = { ["kill:-1:normal"] = { key = "kill:-1:normal", n = 3, mean = 40, m2 = 0 } },
        compactCarry = { lastT = {}, lastKill = {}, lastKillMap = {}, where = {}, dead = {} },
    })
    local st = R.FromEvents(store.events, store.archivedCells, store.compactCarry)
    ok(priorOnly(st) and st.cells["kill:-1:normal"] ~= nil,
        "a save compacted before farming tracking uses the prior and keeps other rate cells")
    H.Attach(store)
    H.Compact(store, 3, R)
    H.Compact(store, #store.events, R)
    st = R.FromEvents(store.events, store.archivedCells, store.compactCarry)
    ok(priorOnly(st) and store.compactCarry.farmLegacy == true,
        "further compaction of an older compacted save keeps farming at the prior")
    for _, pack in ipairs({
        { archivedCount = 10 },
        { archivedCells = { ["kill:-1:normal"] = { key = "kill:-1:normal", n = 3, mean = 40, m2 = 0 } } },
        { archivedCount = 10, compactCarry = "bad" },
    }) do
        pack.events = session()
        H.Attach(pack)
        local loaded = R.FromEvents(pack.events, pack.archivedCells, pack.compactCarry)
        ok(priorOnly(loaded), "an older compacted save without a farming boundary uses the prior")
    end
    local fresh = H.Attach({ version = 1, events = session() })
    H.Attach(fresh)
    local loaded = R.FromEvents(fresh.events, fresh.archivedCells, fresh.compactCarry)
    ok(loaded.cells["farmactive:A"] and loaded.cells["farmactive:A"].sessions == 1,
        "an uncompacted older save still measures its farming sessions")
end

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
