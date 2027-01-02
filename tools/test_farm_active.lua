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
    local per = E.MobXp(29, 30, false)
    local rate, k = E.FarmRate(29, false, { level = 30, cells = {}, rested = 0 })
    local model = k.value
    ok(near(rate, per / (model / (1 - E.WAIT_SHARE)) * 60, 1e-6),
        "no-data FarmRate divides the full-cycle kill time by 1 - WAIT_SHARE")

    -- A character with stored sessions without calibration data uses WAIT_SHARE.
    local legacy = E.FarmRate(29, false, { level = 30, cells = {
        ["farmactive:A"] = { key = "farmactive:A", sessions = 3, chain = 50, span = 100 },
    }, rested = 0, who = { char = "A" } })
    ok(near(legacy, rate, 1e-6), "stored farming totals without calibration data use WAIT_SHARE")

    -- Each session: 21 kills in two chains, with 48 s between chained kills and 320 s between chains.
    -- Kills that start a chain are excluded from both chain XP and session XP.
    local function sessions(char, count, xp, startXp, restedScale)
        local ev = {}
        local scale = restedScale or 1
        for j = 1, count do
            local start = (j - 1) * 2000
            for i = 0, 20 do
                local e = kill(start + i * 48 + (i >= 11 and 272 or 0), char)
                local base = (i == 0 or i == 11) and (startXp or xp) or xp
                e.xp = base * scale
                e.rested = base * (scale - 1) * 2
                ev[#ev + 1] = e
            end
            ev[#ev + 1] = { t = start + 20 * 48 + 277, type = "turnin", char = char, xp = 2500 }
        end
        return ev
    end

    -- Set the logged XP to reproduce the model exactly at the character's shrunk fraction.
    local function xpFor(count)
        local st = R.FromEvents(sessions("A", count, 100))
        local cell = st.cells["farmactive:A"]
        local frac = (count * (cell.chain / cell.span) + 12 * Lr.ACTIVE_PRIOR) / (count + 12)
        local chainModel = E.MobXp(29, 30, false) / Lr.Kill(st.cells, -1, false).value * 60
        local chainXp = chainModel * (cell.chain / count) / 60
        local sessionXp = chainModel * frac * (cell.span / count) / 60
        return chainXp / 19, frac, (sessionXp - chainXp) / 2
    end

    local xp, frac, startXp = xpFor(3)
    local ev = sessions("A", 3, xp, startXp)
    local st = R.FromEvents(ev)
    local cal = Lr.FarmCalibration(st.cells, "A", E.MobXp)
    ok(cal.sessions == 3 and cal.pass, "a character with three sessions within 10% passes calibration")
    local c = st.cells["farmactive:A"]
    ok(c.cal and near(c.cal.xp, 57 * xp) and near(c.cal.chainXp, 57 * xp),
        "calibration counts kill XP only and excludes quest turn-in XP")
    local withChar, kc = E.FarmRate(29, false, { level = 30, cells = st.cells, rested = 0, who = { char = "A" } })
    ok(near(withChar, per / (kc.value / frac) * 60, 1e-6),
        "FarmRate uses the shrunk active fraction of a character that passes calibration")
    local listed = Lr.FarmCalibration(R.List(st.cells), "A", E.MobXp)
    ok(listed.pass and near(listed.model, cal.model), "calibration gives the same result from a cell list")

    local xp2, _, start2 = xpFor(2)
    local two = R.FromEvents(sessions("A", 2, xp2, start2))
    local one = R.FromEvents(sessions("A", 1, xp, startXp))
    local function waitRate(cells)
        local r, kk = E.FarmRate(29, false, { level = 30, cells = cells, rested = 0, who = { char = "A" } })
        return near(r, per / (kk.value / (1 - E.WAIT_SHARE)) * 60, 1e-6)
    end
    ok(not Lr.FarmCalibration(one.cells, "A", E.MobXp).pass and waitRate(one.cells),
        "a character with one farming session counts as no-data and uses WAIT_SHARE")
    ok(not Lr.FarmCalibration(two.cells, "A", E.MobXp).pass and waitRate(two.cells),
        "a character with two farming sessions uses WAIT_SHARE")
    local off = R.FromEvents(sessions("A", 3, xp * 1.5, startXp * 1.5))
    ok(not Lr.FarmCalibration(off.cells, "A", E.MobXp).pass and waitRate(off.cells),
        "a character whose rate is more than 10% off uses WAIT_SHARE")

    local other = R.FromEvents(sessions("B", 3, xp * 1.5, startXp * 1.5))
    for k, cell in pairs(other.cells) do
        if k == "farmactive:B" then st.cells[k] = cell end
    end
    local bRate, bKill = E.FarmRate(29, false, { level = 30, cells = st.cells, rested = 0, who = { char = "B" } })
    ok(near(bRate, per / (bKill.value / (1 - E.WAIT_SHARE)) * 60, 1e-6)
        and Lr.FarmCalibration(st.cells, "A", E.MobXp).pass,
        "one character failing calibration does not change another character's result")
    local anonymous, anonymousKill = E.FarmRate(29, false, { level = 30, cells = st.cells, rested = 0 })
    ok(near(anonymous, per / (anonymousKill.value / (1 - E.WAIT_SHARE)) * 60, 1e-6),
        "FarmRate without a character uses WAIT_SHARE")

    local totalXp = 57 * xp
    local rested = R.FromEvents(sessions("A", 3, xp, startXp, 2))
    ok(near(rested.cells["farmactive:A"].cal.xp, totalXp), "calibration removes the rested bonus from kill XP")

    local delayed = sessions("A", 3, xp, startXp)
    local live = R.NewState()
    for _, e in ipairs(delayed) do
        local saved = e.xp
        if e.type == "kill" then e.xp = nil end
        R.Feed(live, e)
        if e.type == "kill" then e.xp = saved end
    end
    ok(near(live.cells["farmactive:A"].cal.xp, totalXp), "kill XP logged after the kill is included in calibration")

    local store = H.Attach({ events = {} })
    for _, e in ipairs(ev) do store.events[#store.events + 1] = e end
    H.Compact(store, 30, R)
    H.Compact(store, 30, R)
    local rebuilt = R.FromEvents(store.events, store.archivedCells, store.compactCarry)
    local rc = Lr.FarmCalibration(rebuilt.cells, "A", E.MobXp)
    ok(rc.pass == cal.pass and near(rc.model, cal.model) and near(rc.logged, cal.logged)
        and near(rc.modelInChain, cal.modelInChain), "compaction preserves per-mob calibration data")

    for _, bad in ipairs({ "bad", { xp = 0 / 0, chainXp = 1, mobs = {} },
                           { xp = 100, chainXp = 90, mobs = { x = { level = 30, mob = 29, secs = -1, weighted = 1 } } } }) do
        local copy = R.CopyCells(st.cells)
        copy["farmactive:A"].cal = bad
        local cleaned = R.FromEvents({}, copy)
        ok(cleaned.cells["farmactive:A"] ~= nil and cleaned.cells["farmactive:A"].cal == nil and waitRate(copy),
            "corrupt calibration data is dropped and farming uses WAIT_SHARE")
    end
    ok(near(E.WAIT_SHARE, 0.1), "quest objective time keeps WAIT_SHARE")
end


-- M1: 3 sessions, each 5 chains of 5 kills, spaced at the full-cycle kill prior.
do
    -- Tess's repro spaces kills at 44.36 s and records that cycle, so Learn.Kill blends toward it.
    local kSecs = 44.36
    local xp = E.MobXp(30, 30, false)
    local evs, t = {}, 1000
    for _ = 1, 3 do
        for _ = 1, 5 do
            for k = 0, 4 do
                evs[#evs + 1] = { type = "kill", t = t + k * kSecs, char = "M1-", level = 30, mobLevel = 30,
                    xp = xp, rested = 0, uiMapId = 1443, cycleSeconds = kSecs }
            end
            evs[#evs + 1] = { type = "vendor", t = t + 4 * kSecs + 30, char = "M1-" }
            t = t + 4 * kSecs + 60
        end
        evs[#evs + 1] = { type = "logout", t = t + 10, char = "M1-" }
        t = t + 2000
    end
    local st = R.FromEvents(evs)
    local cal = Lr.FarmCalibration(st.cells, "M1-", E.MobXp)
    local c = st.cells["farmactive:M1-"]
    -- At exact speed, logged XP excludes each chain's first kill, so the logged session rate is
    -- the kill rate times the chain share. The gate checks the shrunk fraction that is applied.
    local raw = c.chain / c.span
    local applied = E.FarmRate(30, false, { level = 30, cells = st.cells, rested = 0, who = { char = "M1-" } })
    ok(cal.sessions == 3 and cal.pass and math.abs(cal.inChainError) <= 0.01
        and near(c.cal.xp, 3 * 5 * 4 * xp) and near(cal.logged, xp / kSecs * 60 * raw)
        and near(cal.model, xp / kSecs * 60 * cal.fraction) and near(applied, cal.model),
        string.format("exact-speed 3x5x5 farming excludes chain-start XP and checks the shrunk fraction (%.2f%%, %.2f%%)",
            (cal.inChainError or 0) * 100, (cal.error or 0) * 100))
end

-- M2: a save compacted before farming tracking still records new sessions.
do
    local store = { schema = 1, events = {}, archivedCount = 500, archivedCells = {}, compactCarry = { lastKill = {} } }
    H.Attach(store)
    local t = 10000
    for _ = 1, 3 do
        for i = 0, 21 do
            H.Record(store, { type = "kill", t = t + i * 45, char = "Leg-", level = 30, mobLevel = 30,
                xp = 195, rested = 0, uiMapId = 1443 }, R)
        end
        H.Record(store, { type = "logout", t = t + 22 * 45 + 10, char = "Leg-" }, R)
        t = t + 3000
    end
    local reload = R.FromEvents(store.events, store.archivedCells, store.compactCarry)
    local c = reload.cells["farmactive:Leg-"]
    ok(c and c.sessions == 3 and c.cal ~= nil, "new farming sessions on a previously compacted save are tracked")
    H.Compact(store, 20, R)
    local after = R.FromEvents(store.events, store.archivedCells, store.compactCarry)
    local d = after.cells["farmactive:Leg-"]
    ok(d and d.sessions == 3 and d.cal ~= nil, "new farming sessions on a previously compacted save survive compaction")
end

-- M3: quest progress between a kill and its delayed XP must not drop that XP.
do
    local live = R.NewState()
    local log = {}
    for i = 0, 21 do
        local k = { type = "kill", t = 1000 + i * 50, char = "M3-", level = 30, mobLevel = 30, uiMapId = 1443 }
        log[#log + 1] = k
        R.Feed(live, k)
        local p = { type = "loot", t = 1000 + i * 50 + 0.3, char = "M3-", itemId = 1234 }
        log[#log + 1] = p
        R.Feed(live, p)
        k.xp = 300
        k.rested = 0
    end
    local out = { type = "logout", t = 3000, char = "M3-" }
    log[#log + 1] = out
    R.Feed(live, out)
    local reload = R.FromEvents(log)
    local a, b = live.cells["farmactive:M3-"], reload.cells["farmactive:M3-"]
    ok(a and b and a.cal and b.cal and near(a.cal.xp, b.cal.xp) and a.cal.xp > 0,
        "kill XP that arrives after another event is kept in the live rates")
end

-- L1: a qualifying session with no chained kills must not erase later calibration.
do
    local evs, t = {}, 1000
    local function good()
        for i = 0, 21 do
            evs[#evs + 1] = { type = "kill", t = t + i * 45, char = "L1-", level = 30, mobLevel = 30,
                xp = 195, rested = 0, uiMapId = 1443 }
        end
        evs[#evs + 1] = { type = "logout", t = t + 22 * 45 + 10, char = "L1-" }
        t = t + 3000
    end
    for _ = 1, 3 do good() end
    for i = 0, 19 do
        evs[#evs + 1] = { type = "kill", t = t + i * 130, char = "L1-", level = 30, mobLevel = 30,
            xp = 195, rested = 0, uiMapId = 1443 }
    end
    evs[#evs + 1] = { type = "logout", t = t + 20 * 130, char = "L1-" }
    t = t + 4000
    for _ = 1, 3 do good() end
    local st = R.FromEvents(evs)
    local c = st.cells["farmactive:L1-"]
    ok(c and c.sessions == 7 and c.cal ~= nil, "a session with no chained kills does not erase later calibration")
end

-- L2: a corrupt carried session is dropped without dropping earlier totals.
do
    local archived = {
        ["farmactive:L2-"] = { key = "farmactive:L2-", sessions = 5, span = 9000, chain = 6500,
            cal = { xp = 30000, chainXp = 27000, mobs = { ["30:30:normal"] = { level = 30, mob = 30, elite = false, secs = 6500, weighted = 6500 } } } },
    }
    local carry = { farmOpen = { ["L2-"] = { chains = { { first = 0, last = 1000, kills = 25, secs = 1e9 } } } } }
    local st = R.FromEvents({ { type = "logout", t = 1100, char = "L2-" } }, archived, carry)
    local c = st.cells["farmactive:L2-"]
    local copied = R.CopyCells(st.cells)["farmactive:L2-"]
    ok(c and c.sessions == 5 and near(c.chain, 6500) and copied and copied.sessions == 5,
        "a corrupt open farming session does not drop earlier stored totals")
end

do
    ok(R.ACTIVE_PRIOR == Lr.ACTIVE_PRIOR and R.ACTIVE_K == Lr.ACTIVE_K and R.FARM_PREFIX == Lr.FARM_PREFIX,
        "farming prior, shrinkage and cell prefix match between stored rates and learned rates")
end

-- The gate checks the same per-mob rate that FarmRate applies to a calibrated character.
do
    local evs, t = {}, 1000
    local groups = {
        { mob = 29, secs = 32, chains = 2 },
        { mob = 30, secs = 50, chains = 2 },
    }
    for _ = 1, 3 do
        for _, g in ipairs(groups) do
            for _ = 1, g.chains do
                for k = 0, 5 do
                    evs[#evs + 1] = { type = "kill", t = t + k * g.secs, char = "Eq-", level = 30,
                        mobLevel = g.mob, xp = E.MobXp(g.mob, 30, false), rested = 0, uiMapId = 1,
                        cycleSeconds = g.secs }
                end
                t = t + 5 * g.secs
                evs[#evs + 1] = { type = "vendor", t = t + 10, char = "Eq-" }
                t = t + 150
            end
        end
        evs[#evs + 1] = { type = "logout", t = t + 10, char = "Eq-" }
        t = t + 2000
    end
    local st = R.FromEvents(evs)
    local c = st.cells["farmactive:Eq-"]
    local frac = Lr.ActiveFraction(st.cells, "Eq-")
    -- Normalize logged XP to the applied rate while retaining measured kill times.
    local total, weights = 0, 0
    for _, m in pairs(c.cal.mobs) do
        local k = Lr.Kill(st.cells, m.mob - m.level, false)
        total = total + E.MobXp(m.mob, m.level, false) / k.measured * 60 * frac * m.weighted
        weights = weights + m.weighted
    end
    local expected = total / weights
    local function at(factor)
        local copy = R.CopyCells(st.cells)
        local cell = copy["farmactive:Eq-"]
        local sessionXp = expected * cell.span / 60 / factor
        cell.cal.xp, cell.cal.chainXp = sessionXp, sessionXp
        return copy
    end
    local cells = at(1)
    local cal = Lr.FarmCalibration(cells, "Eq-", E.MobXp)
    local applied, w = 0, 0
    for _, m in pairs(cells["farmactive:Eq-"].cal.mobs) do
        local rate = E.FarmRate(m.mob, false, { level = m.level, cells = cells, rested = 0, who = { char = "Eq-" } },
            { spawnSpacingYards = 40 })
        applied = applied + rate * m.weighted
        w = w + m.weighted
    end
    ok(cal.pass and near(cal.fraction, frac) and math.abs(c.chain / c.span - frac) > 0.01
        and near(cal.model, expected) and near(cal.model, applied / w),
        "gated farming rate equals the applied FarmRate across mob levels")

    local fallback = true
    for _, factor in ipairs({ 0.89, 1.11 }) do
        local bad = at(factor)
        local bc = Lr.FarmCalibration(bad, "Eq-", E.MobXp)
        if bc.pass then fallback = false end
        for _, m in pairs(bad["farmactive:Eq-"].cal.mobs) do
            local rate, k = E.FarmRate(m.mob, false, { level = m.level, cells = bad, rested = 0, who = { char = "Eq-" } })
            local wait = E.MobXp(m.mob, m.level, false) / (k.value / (1 - E.WAIT_SHARE)) * 60
            if not near(rate, wait) then fallback = false end
        end
    end
    for _, factor in ipairs({ 0.91, 1.09 }) do
        if not Lr.FarmCalibration(at(factor), "Eq-", E.MobXp).pass then fallback = false end
    end
    ok(fallback, "applied farming rate outside 10% in either direction falls back to WAIT_SHARE")
end

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
