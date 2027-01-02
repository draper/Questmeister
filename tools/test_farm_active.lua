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

    local xp, frac, startXp = xpFor(4)
    local ev = sessions("A", 4, xp, startXp)
    local st = R.FromEvents(ev)
    local cal = Lr.FarmCalibration(st.cells, "A", E.MobXp)
    ok(cal.sessions == 4 and cal.pass and cal.leaveOneOut and #cal.leaveOneOut == 4, "a character with four consistent sessions within 10% passes calibration")
    local c = st.cells["farmactive:A"]
    ok(c.cal and near(c.cal.xp, 76 * xp) and near(c.cal.chainXp, 76 * xp),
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
    local xp3, _, start3 = xpFor(3)
    local three = R.FromEvents(sessions("A", 3, xp3, start3))
    local threeFit = Lr.FarmSessionCheck(three.cells, three.cells["farmactive:A"].cal.entries, E.MobXp, "A")
    ok(threeFit and math.abs(threeFit.error) <= 0.10
        and not Lr.FarmCalibration(three.cells, "A", E.MobXp).pass and waitRate(three.cells),
        "a character with three sessions within 10% fails calibration and uses WAIT_SHARE")
    local off = R.FromEvents(sessions("A", 4, xp * 1.5, startXp * 1.5))
    ok(not Lr.FarmCalibration(off.cells, "A", E.MobXp).pass and waitRate(off.cells),
        "a character whose rate is more than 10% off uses WAIT_SHARE")

    local other = R.FromEvents(sessions("B", 4, xp * 1.5, startXp * 1.5))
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

    local totalXp = 76 * xp
    local rested = R.FromEvents(sessions("A", 4, xp, startXp, 2))
    ok(near(rested.cells["farmactive:A"].cal.xp, totalXp), "calibration removes the rested bonus from kill XP")

    local delayed = sessions("A", 4, xp, startXp)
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


-- M1: 4 sessions, each 5 chains of 5 kills, spaced at the full-cycle kill prior.
do
    -- Tess's repro spaces kills at 44.36 s and records that cycle, so Learn.Kill blends toward it.
    local kSecs = 44.36
    local xp = E.MobXp(30, 30, false)
    local evs, t = {}, 1000
    for _ = 1, 4 do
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
    local expectedKill = Lr.Kill(st.cells, 0, false).value
    ok(cal.sessions == 4 and cal.pass and math.abs(cal.error) <= 0.10
        and near(c.cal.xp, 4 * 5 * 4 * xp) and near(cal.logged, xp / kSecs * 60 * raw)
        and near(cal.model, xp / expectedKill * 60 * cal.fraction) and near(applied, cal.model),
        string.format("exact-speed 4x5x5 farming excludes chain-start XP and checks the shrunk fraction (%.2f%%, %.2f%%)",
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
    for _ = 1, 4 do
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
        total = total + E.MobXp(m.mob, m.level, false) / k.value * 60 * frac * m.weighted
        weights = weights + m.weighted
    end
    local expected = total / weights
    local function at(factor)
        local copy = R.CopyCells(st.cells)
        local cell = copy["farmactive:Eq-"]
        local sessionXp = expected * cell.span / 60 / factor
        cell.cal.xp, cell.cal.chainXp = sessionXp, sessionXp
        for _, e in ipairs(cell.cal.entries) do
            e.xp, e.chainXp = sessionXp / #cell.cal.entries, sessionXp / #cell.cal.entries
        end
        return copy
    end
    local cells = at(1)
    local cal = Lr.FarmCalibration(cells, "Eq-", E.MobXp)
    local applied, w = 0, 0
    for _, m in pairs(cells["farmactive:Eq-"].cal.mobs) do
        local rate = E.FarmRate(m.mob, false, { level = m.level, cells = cells, rested = 0, who = { char = "Eq-" } })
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

-- Regression checks for calibrated kill time, consistent session totals, and leave-one-out stability.
do
    local function session(char, index, xp)
        local ev, start = {}, 1000 + (index - 1) * 3000
        for i = 0, 20 do
            ev[#ev + 1] = { type = "kill", t = start + i * 50, char = char, level = 30, mobLevel = 30,
                xp = xp, rested = 0, uiMapId = 1443 }
        end
        ev[#ev + 1] = { type = "logout", t = start + 1050, char = char }
        return ev
    end
    local function feed(st, ev)
        for _, e in ipairs(ev) do R.Feed(st, e) end
        return st
    end
    local per = E.MobXp(30, 30, false)
    local function matchingXp(count)
        local frac = (count + Lr.ACTIVE_K * Lr.ACTIVE_PRIOR) / (count + Lr.ACTIVE_K)
        return per / Lr.Kill({}, 0, false).value * 50 * frac
    end
    local function calibrated(char, count, st)
        st = st or R.NewState()
        count = count or 4
        for j = 1, count do feed(st, session(char, j, matchingXp(count))) end
        return st
    end
    local function gate(st, char)
        return Lr.FarmCalibration(Lr.Cells(R.List(st.cells)), char, E.MobXp)
    end
    local function farm(st, char, mob, spacing)
        return E.FarmRate(mob or 30, false, { level = 30, cells = Lr.Cells(R.List(st.cells)), rested = 0,
            who = { char = char } }, spacing and { spawnSpacingYards = spacing } or nil)
    end
    local function consistent(st, char)
        local c = st.cells["farmactive:" .. char]
        if not c or not c.cal or type(c.cal.entries) ~= "table" or #c.cal.entries ~= c.sessions then return false end
        local xp, chainXp, chain, span = 0, 0, 0, 0
        for _, e in ipairs(c.cal.entries) do
            xp, chainXp, chain, span = xp + e.xp, chainXp + e.chainXp, chain + e.chain, span + e.span
        end
        return near(xp, c.cal.xp, 1e-5) and near(chainXp, c.cal.chainXp, 1e-5)
            and near(chain, c.chain, 1e-5) and near(span, c.span, 1e-5)
    end

    local function setXp(st, char, factors)
        local c = st.cells["farmactive:" .. char]
        c.cal.xp, c.cal.chainXp = 0, 0
        for i, e in ipairs(c.cal.entries) do
            e.xp = matchingXp(#c.cal.entries) * 20 * factors[i]
            e.chainXp = e.xp
            c.cal.xp = c.cal.xp + e.xp
            c.cal.chainXp = c.cal.chainXp + e.chainXp
        end
    end

    local unstable = calibrated("G-", 4)
    local actual = Lr.Kill({}, 0, false).value / Lr.Kill(unstable.cells, 0, false).value
    setXp(unstable, "G-", { 0.93 * actual, 0.93 * actual, 0.93 * actual, 1.45 * actual })
    local g = gate(unstable, "G-")
    local outside = false
    for _, err in ipairs(g.leaveOneOut or {}) do
        if math.abs(err) > 0.10 then outside = true end
    end
    local unstableRate, uk = farm(unstable, "G-")
    ok(g.sessions == 4 and g.error and math.abs(g.error) <= 0.10 and #g.leaveOneOut == 4 and outside
        and not g.pass and near(unstableRate, per / (uk.value / (1 - E.WAIT_SHARE)) * 60, 1e-6),
        "four sessions fail calibration when one leave-one-out fit is outside 10%")
    local again = gate(unstable, "G-")
    local deterministic = again.pass == g.pass and again.leaveOneOut and #again.leaveOneOut == 4
    for i = 1, 4 do
        if not g.leaveOneOut or not again.leaveOneOut or again.leaveOneOut[i] ~= g.leaveOneOut[i] then deterministic = false end
    end
    ok(deterministic, "repeated calibration gives the same leave-one-out results")

    -- Each leave-one-out fit recomputes the shrunk fraction from the remaining sessions.
    local varied = calibrated("V-", 4)
    local vc = varied.cells["farmactive:V-"]
    local first = vc.cal.entries[1]
    -- Make one session less active by extending its span and its weights.
    first.span = first.span + 300
    vc.span = vc.span + 300
    for k, m in pairs(first.mobs) do
        local before = m.weighted
        m.weighted = m.secs * first.span / first.chain
        vc.cal.mobs[k].weighted = vc.cal.mobs[k].weighted + m.weighted - before
    end
    local vg = gate(varied, "V-")
    local looOk = vg.leaveOneOut and #vg.leaveOneOut == 4 and consistent(varied, "V-")
    for i = 1, 4 do
        local chain, span, xp, weighted = 0, 0, 0, 0
        for j, e in ipairs(vc.cal.entries) do
            if j ~= i then
                chain, span, xp = chain + e.chain, span + e.span, xp + e.xp
                for _, m in pairs(e.mobs) do weighted = weighted + m.weighted end
            end
        end
        local f = (3 * (chain / span) + Lr.ACTIVE_K * Lr.ACTIVE_PRIOR) / (3 + Lr.ACTIVE_K)
        local expected = (per / Lr.Kill(varied.cells, 0, false).value * f * 60) / (xp / span * 60) - 1
        if not looOk or weighted <= 0 or not near(vg.leaveOneOut[i], expected, 1e-6) then looOk = false end
    end
    ok(looOk, "each leave-one-out fit uses the shrunk fraction and kill time of the remaining sessions")

    for _, sample in ipairs({ 0.1, 4 }) do
        local st = calibrated("H-", 4)
        local key = Lr.KillKey(2, false)
        st.cells[key] = { key = key, n = 1, mean = sample, m2 = 0 }
        local model = Lr.ModelKillSeconds(2, false)
        local shrunk = (sample + 12 * model) / 13
        local cal = gate(st, "H-")
        local rate, k = farm(st, "H-", 32)
        local xp32 = E.MobXp(32, 30, false)
        ok(cal.pass and near(k.value, shrunk) and near(rate, xp32 / shrunk * cal.fraction * 60, 1e-6)
            and rate <= xp32 / (0.7 * model) * cal.fraction * 60
            and rate < xp32 / model * 60 * 1.1,
            string.format("a single %.1f s kill sample gives a shrunk and sane calibrated FarmRate (%.2f XP/min)", sample, rate))

        -- The same sample is used by the gate when that mob level is part of the farming sessions.
        local st2 = calibrated("H-", 4)
        local c = st2.cells["farmactive:H-"]
        st2.cells[Lr.KillKey(0, false)] = { key = Lr.KillKey(0, false), n = 1, mean = sample, m2 = 0 }
        local even = Lr.ModelKillSeconds(0, false)
        local evenShrunk = (sample + 12 * even) / 13
        local frac = Lr.ActiveFraction(st2.cells, "H-")
        local expected = per / evenShrunk * frac * 60
        local total = expected * c.span / 60
        c.cal.xp, c.cal.chainXp = total, total
        for _, e in ipairs(c.cal.entries) do e.xp, e.chainXp = total / 4, total / 4 end
        local cal2 = gate(st2, "H-")
        ok(cal2.pass and near(cal2.model, expected, 1e-6) and near(farm(st2, "H-"), expected, 1e-6),
            string.format("the calibration gate uses the same shrunk kill time for a single %.1f s sample", sample))

        st.cells[key] = { key = key, n = 1000, mean = sample, m2 = 0 }
        local clamped, ck = farm(st, "H-", 32)
        ok(gate(st, "H-").pass and near(ck.value, 0.7 * model)
            and near(clamped, xp32 / (0.7 * model) * cal.fraction * 60, 1e-6),
            string.format("many %.1f s kill samples clamp calibrated FarmRate at 0.7 times the model", sample))

        local nearRate = farm(st, "H-", 32, 10)
        local farRate = farm(st, "H-", 32, 200)
        st.cells[key] = { key = key, n = 1, mean = sample, m2 = 0 }
        local spaced, sk = farm(st, "H-", 32, 200)
        local spacedModel = math.max(1, model + E.SearchSeconds({ spawnSpacingYards = 200 }) - Lr.SEARCH)
        ok(gate(st, "H-").pass and nearRate > farRate
            and near(sk.value, (sample + 12 * spacedModel) / 13)
            and near(spaced, xp32 / sk.value * cal.fraction * 60, 1e-6),
            string.format("calibrated FarmRate accounts for spawn spacing after a %.1f s sample", sample))
    end
    do
        local st = calibrated("H-", 4)
        st.cells[Lr.KillKey(2, false)] = { key = Lr.KillKey(2, false), n = 1000, mean = 500, m2 = 0 }
        local rate, k = farm(st, "H-", 32)
        local cal = gate(st, "H-")
        ok(cal.pass and near(k.value, 1.5 * Lr.ModelKillSeconds(2, false))
            and near(rate, E.MobXp(32, 30, false) / k.value * cal.fraction * 60, 1e-6),
            "very slow kill samples clamp calibrated FarmRate at 1.5 times the model")
    end

    -- Older totals without calibration are replaced by the sessions that do have calibration.
    local legacy = {
        ["farmactive:M-"] = { key = "farmactive:M-", sessions = 3, span = 3000, chain = 2250 },
    }
    local mixed = R.FromEvents({}, legacy, { farmOpen = {} })
    calibrated("M-", 4, mixed)
    local mc = mixed.cells["farmactive:M-"]
    local mg = gate(mixed, "M-")
    local mx = 4 * 20 * matchingXp(4)
    ok(mc.sessions == 4 and near(mc.span, 4000) and near(mc.chain, 4000) and near(mc.cal.xp, mx, 1e-5)
        and consistent(mixed, "M-") and mg.pass and near(mg.logged, mx / 4000 * 60, 1e-5),
        "calibration numerator and denominator use the identical sessions after older uncalibrated totals")

    -- A carried session with missing or corrupt calibration adds neither XP nor time.
    for index, bad in ipairs({ false, { xp = math.huge, chainXp = 1, mobs = {} } }) do
        local base = calibrated("C-", 4)
        local open = { chains = { { first = 20000, last = 21000, kills = 25, secs = 1000 } }, kills = 25 }
        if bad then open.cal = bad end
        local st = R.FromEvents({ { type = "logout", t = 21100, char = "C-" } }, base.cells,
            { farmOpen = { ["C-"] = open } })
        local c = st.cells["farmactive:C-"]
        local cal = gate(st, "C-")
        ok(c.sessions == 4 and near(c.span, 4000) and near(c.chain, 4000) and near(c.cal.xp, mx, 1e-5)
            and consistent(st, "C-") and cal.pass and near(cal.logged, c.cal.xp / c.span * 60, 1e-5),
            "a carried session without usable calibration adds no time or XP (" .. index .. ")")
    end
    do
        local st = calibrated("C-", 4)
        local bad = session("C-", 5, 100)
        bad[5].xp = math.huge
        feed(st, bad)
        -- Invalid event XP is treated like any other invalid XP value, consistently across both totals.
        local c = st.cells["farmactive:C-"]
        ok(consistent(st, "C-") and near(c.cal.xp, mx + 19 * 100, 1e-5),
            "invalid kill XP keeps calibration numerator and denominator on the same sessions")

        local saved = R.CopyCells(calibrated("C-", 4).cells)
        saved["farmactive:C-"].span = saved["farmactive:C-"].span + 1000
        saved["farmactive:C-"].sessions = 5
        saved["farmactive:C-"].chain = saved["farmactive:C-"].chain + 1000
        ok(not Lr.FarmCalibration(saved, "C-", E.MobXp).pass,
            "previously saved totals that mix different session sets do not pass calibration")
    end

    -- Delayed XP updates the stored session and does not leak into the next or previous session.
    do
        local st = R.NewState()
        local one = session("D-", 1, matchingXp(4))
        local last = one[21]
        local finalXp = last.xp
        last.xp = nil
        feed(st, one)
        last.xp = finalXp
        R.FlushFarm(st)
        local c = st.cells["farmactive:D-"]
        local firstGood = consistent(st, "D-") and near(c.cal.entries[1].xp, finalXp * 20, 1e-5)

        local two = session("D-", 2, matchingXp(4))
        local restored
        for i, e in ipairs(two) do
            local before = e.xp
            if e.type == "kill" then e.xp = nil end
            R.Feed(st, e)
            if e.type == "kill" then e.xp = before end
            if i == 2 then
                R.FlushFarm(st)
                restored = near(c.cal.entries[1].xp, finalXp * 20, 1e-5)
            end
        end
        R.FlushFarm(st)
        ok(firstGood and restored and consistent(st, "D-") and near(c.cal.entries[1].xp, finalXp * 20, 1e-5)
            and near(c.cal.entries[2].xp, matchingXp(4) * 20, 1e-5),
            "delayed XP is added only to the stored session of that kill")

        local store = H.Attach({ events = {} })
        for j = 1, 4 do
            for _, e in ipairs(session("P-", j, matchingXp(4))) do store.events[#store.events + 1] = e end
        end
        H.Compact(store, 30, R)
        local rebuilt = R.FromEvents(store.events, store.archivedCells, store.compactCarry)
        ok(consistent(rebuilt, "P-") and gate(rebuilt, "P-").pass,
            "compaction preserves the individual sessions used by leave-one-out checks")
    end

    do
        local ev = { { type = "kill", t = "bad", char = "S-" } }
        -- Two legacy positions: the invalid event and the vendor event.
        ev[#ev + 1] = { type = "vendor", t = 1, char = "S-" }
        for _, e in ipairs(session("S-", 1, 100)) do ev[#ev + 1] = e end
        local st = R.FromEvents(ev, {}, { farmOpen = {}, farmSkip = 2 })
        local c = st.cells["farmactive:S-"]
        ok(c and c.sessions == 1 and near(c.span, 1000) and (st.farmSkip or 0) == 0,
            "skipping earlier farming events counts an event with an invalid timestamp")
    end

    do
        local store = { events = {} }
        local ev = session("R-", 1, 100)
        local last = ev[21]
        last.xp = nil
        store.events = ev
        QM.Data.Port.Start({ store = store })
        local logic = QM.Bus.Port("Logic")
        local got
        local token = logic.Subscribe("RatesLoaded", function(m) got = m end)
        last.xp = 100
        logic.Publish("RatesRead", {})
        local c = got and Lr.Cells(got.cells)["farmactive:R-"]
        ok(c and c.cal and near(c.cal.xp, 2000) and c.cal.entries and near(c.cal.entries[1].xp, 2000),
            "reading rates includes kill XP received after the farming session ended")
        if token then QM.Bus.Unsubscribe(token) end
        QM.Data.Port.Stop()
    end

    local shipped = true
    local toc = io.open(REPO .. "/Questmeister/Questmeister.toc", "r")
    if toc then
        for line in toc:lines() do
            line = line:gsub("\r", "")
            if line ~= "" and line:sub(1, 1) ~= "#" then
                local name = line:gsub("\\", "/")
                local f = io.open(REPO .. "/Questmeister/" .. name, "r")
                if name:lower():find("farm_robustness", 1, true) then shipped = false end
                if f then
                    local content = f:read("*a"):lower()
                    f:close()
                    if content:find("bootstrap", 1, true) or content:find("farm_robustness", 1, true) then
                        shipped = false
                    end
                end
            end
        end
        toc:close()
    else
        shipped = false
    end
    ok(shipped, "the shipped addon does not include or run the bootstrap diagnostics")

    ok(_G.farmNumber == nil and _G.farmTotals == nil and _G.copyFarmCal == nil,
        "farming storage helpers are not global functions")
end

-- The gate evaluates each recorded spot with the same spacing that FarmRate applies.
do
    local function deepEqual(a, b)
        if type(a) ~= type(b) then return false end
        if type(a) ~= "table" then return a == b end
        for k, v in pairs(a) do if not deepEqual(v, b[k]) then return false end end
        for k in pairs(b) do if a[k] == nil then return false end end
        return true
    end
    local char = "SP-"
    local function makeSession(j, spacing, xp, mob)
        mob = mob or 30
        local out, start = {}, 1000 + (j - 1) * 3000
        for i = 0, 20 do
            out[#out + 1] = { type = "kill", t = start + i * 50, char = char, level = 30, mobLevel = mob,
                mobId = 100, xp = xp or 150, rested = 0, uiMapId = 1443, spawnSpacingYards = spacing }
        end
        out[#out + 1] = { type = "logout", t = start + 1050, char = char }
        return out
    end
    local function append(dst, src)
        for _, e in ipairs(src) do dst[#dst + 1] = e end
        return dst
    end
    local function build(first, last, spacings, special)
        local ev = {}
        for j = first, last do
            local sp
            if spacings then sp = spacings[(j - 1) % #spacings + 1] end
            if sp == false then sp = nil end
            local mob = special and j < special and 28 or 30
            append(ev, makeSession(j, sp, special and j < special and 900 or 150, mob))
        end
        return ev
    end
    local function fitXp(cells)
        local c = cells["farmactive:" .. char]
        local frac = Lr.ActiveFraction(cells, char)
        local total = 0
        for _, e in ipairs(c.cal.entries) do
            local xp, weight = 0, 0
            for _, m in pairs(e.mobs) do
                local search = m.spawnSpacingYards and E.SearchSeconds({ spawnSpacingYards = m.spawnSpacingYards }) or nil
                local k = Lr.Kill(cells, m.mob - m.level, m.elite == true, search)
                xp = xp + E.MobXp(m.mob, m.level, m.elite == true) / k.value * 60 * frac * m.weighted
                weight = weight + m.weighted
            end
            e.xp = weight > 0 and (xp / weight) * e.span / 60 or 0
            e.chainXp = e.xp
            total = total + e.xp
        end
        c.cal.xp, c.cal.chainXp = total, total
    end

    for _, spacing in ipairs({ 15, 160 }) do
        local ev = build(1, 4, { spacing })
        local cells = R.CopyCells(R.FromEvents(ev).cells)
        fitXp(cells)
        local mapped = Lr.Cells(R.List(cells))
        local cal = Lr.FarmCalibration(mapped, char, E.MobXp)
        local rate = E.FarmRate(30, false, { level = 30, cells = mapped, rested = 0, who = { char = char } },
            { spawnSpacingYards = spacing })
        local stored = cells["farmactive:" .. char].cal.entries[1].mobs
        local saved
        for _, m in pairs(stored) do saved = m.spawnSpacingYards end
        local loo = cal.leaveOneOut and #cal.leaveOneOut == 4
        for _, err in ipairs(cal.leaveOneOut or {}) do
            if math.abs(err) > 0.10 then loo = false end
        end
        ok(cal.pass and saved == spacing and loo and near(cal.model, rate, 1e-6),
            string.format("the gate's applied rate equals FarmRate at a %d yard spawn spacing", spacing))

        local store = { events = ev }
        H.Attach(store)
        H.Compact(store, 30, R) -- within the second session, which remains open
        local reloaded = R.FromEvents(store.events, store.archivedCells, store.compactCarry)
        local direct = R.FromEvents(ev)
        ok(deepEqual(reloaded.cells["farmactive:" .. char], direct.cells["farmactive:" .. char]),
            string.format("compaction preserves %d yard spawn spacing across open and completed sessions", spacing))
    end

    do
        local cells = R.CopyCells(R.FromEvents(build(1, 4, { 15, 160, false })).cells)
        fitXp(cells)
        local mapped = Lr.Cells(R.List(cells))
        local cal = Lr.FarmCalibration(mapped, char, E.MobXp)
        local sum, weights, defaults = 0, 0, 0
        for _, e in ipairs(cells["farmactive:" .. char].cal.entries) do
            for _, m in pairs(e.mobs) do
                local o = { spawnSpacingYards = m.spawnSpacingYards }
                if not m.spawnSpacingYards then defaults = defaults + 1 end
                local rate = E.FarmRate(m.mob, false, { level = m.level, cells = mapped, rested = 0,
                    who = { char = char } }, o)
                sum, weights = sum + rate * m.weighted, weights + m.weighted
            end
        end
        ok(cal.pass and defaults == 1 and near(cal.model, sum / weights, 1e-6),
            "mixed sessions use each recorded spot's spacing and the default only for a default spot")
    end

    -- Live recording takes the spacing from the same quest objective used by the optimizer.
    do
        local position = { uiMapId = 1443, x = 0.20, y = 0.20 }
        QM.Data.Port.Start({ store = { events = {} }, spot = function() return position end })
        local facts = QM.Data.Port.StampFacts({ questId = 900001, objectives = {
            { type = "monster", targetIds = { "q900001:1" }, mobLevelMin = 30, mobLevelMax = 30,
              spawnSpacingYards = 160, locations = { { uiMapId = 1443, x = 0.20, y = 0.20 } } },
            { type = "monster", targetIds = { "npc:100" }, mobLevelMin = 30, mobLevelMax = 30,
              locations = { { uiMapId = 1443, x = 0.80, y = 0.80 } } },
        } })
        -- The optimizer uses the first objective for a mob; give the second spot another target.
        facts.objectives[2].targetIds = { "q900001:2" }
        QM.Data.Port.StampFacts(facts)
        local events = build(1, 4)
        for _, e in ipairs(events) do QM.Data.Port.Record(e) end
        position = { uiMapId = 1443, x = 0.80, y = 0.80 }
        local other = makeSession(5, nil, 150)
        for _, e in ipairs(other) do QM.Data.Port.Record(e) end
        local port = QM.Data.Port
        local state = port.rates
        local c = state.cells["farmactive:" .. char]
        local function onlySpacing(e)
            for _, m in pairs(e.mobs) do return m.spawnSpacingYards end
        end
        local first = c and c.cal.entries[1]
        local fifth = c and c.cal.entries[5]
        local savedOk = first and fifth and events[2].spawnSpacingYards == 160
            and onlySpacing(first) == 160 and onlySpacing(fifth) == nil
        local rebuilt = R.FromEvents(port.env.store.events, port.env.store.archivedCells, port.env.store.compactCarry)
        ok(savedOk and deepEqual(rebuilt.cells["farmactive:" .. char], c),
            "live kills record the spacing of their farm spot and reload with the same spacing")
        if savedOk then
            local cells = R.CopyCells(state.cells)
            fitXp(cells)
            local mapped = Lr.Cells(R.List(cells))
            local cal = Lr.FarmCalibration(mapped, char, E.MobXp)
            local sum, w = 0, 0
            for _, e in ipairs(cells["farmactive:" .. char].cal.entries) do
                for _, m in pairs(e.mobs) do
                    local o = m.spawnSpacingYards and facts.objectives[1] or facts.objectives[2]
                    sum = sum + E.FarmRate(30, false, { level = 30, cells = mapped, rested = 0,
                        who = { char = char } }, o) * m.weighted
                    w = w + m.weighted
                end
            end
            ok(cal.pass and near(cal.model, sum / w, 1e-6),
                "live recorded sessions calibrate against the FarmRate of the same objectives")
        end
        local checked = QM.Entities.Check("SessionEvent", events[2])
        ok(checked, "recorded spawn spacing is a valid session event field")
        port.Stop()
    end

    -- Rolling window: old, inconsistent sessions fall out of XP and time together.
    do
        local count = R.FARM_MAX_SESSIONS + 5
        local spacings = { 15, 160, false, 80 }
        local all = build(1, count, spacings, 6)
        local live = R.FromEvents(all)
        local keptEvents = {}
        for _, e in ipairs(all) do
            if e.t >= 1000 + 5 * 3000 then keptEvents[#keptEvents + 1] = e end
        end
        local kept = R.FromEvents(keptEvents)
        local a, b = live.cells["farmactive:" .. char], kept.cells["farmactive:" .. char]
        ok(a.sessions == 20 and #a.cal.entries == 20 and deepEqual(a.cal.entries, b.cal.entries)
            and near(a.cal.xp, b.cal.xp, 1e-6) and near(a.cal.chainXp, b.cal.chainXp, 1e-6)
            and near(a.chain, b.chain, 1e-6) and near(a.span, b.span, 1e-6)
            and a.cal.mobs["30:28:normal"] == nil,
            "the rolling window keeps the latest 20 sessions in both XP and time")
        local oldMobs = false
        for _, m in pairs(a.cal.mobs) do if m.mob == 28 then oldMobs = true end end

        local lc, kc = R.CopyCells(live.cells), R.CopyCells(kept.cells)
        -- Use one shared set of kill-time measurements for the comparison.
        for k in pairs(lc) do if k ~= "farmactive:" .. char then lc[k] = nil end end
        for k in pairs(kc) do if k ~= "farmactive:" .. char then kc[k] = nil end end
        local calA = Lr.FarmSessionCheck(lc, lc["farmactive:" .. char].cal.entries, E.MobXp, char)
        local calB = Lr.FarmSessionCheck(kc, kc["farmactive:" .. char].cal.entries, E.MobXp, char)
        fitXp(lc)
        for i, e in ipairs(lc["farmactive:" .. char].cal.entries) do
            kc["farmactive:" .. char].cal.entries[i].xp = e.xp
            kc["farmactive:" .. char].cal.entries[i].chainXp = e.chainXp
        end
        kc["farmactive:" .. char].cal.xp = lc["farmactive:" .. char].cal.xp
        kc["farmactive:" .. char].cal.chainXp = lc["farmactive:" .. char].cal.chainXp
        local ga = Lr.FarmCalibration(Lr.Cells(R.List(lc)), char, E.MobXp)
        local gb = Lr.FarmCalibration(Lr.Cells(R.List(kc)), char, E.MobXp)
        local same = ga.pass and ga.pass == gb.pass and near(ga.model, gb.model, 1e-6)
            and near(ga.logged, gb.logged, 1e-6) and near(ga.fraction, gb.fraction)
            and ga.leaveOneOut and #ga.leaveOneOut == 20
        for i = 1, 20 do
            if not same or not near(ga.leaveOneOut[i], gb.leaveOneOut and gb.leaveOneOut[i], 1e-6) then same = false end
        end
        ok(not oldMobs and same and calA and calB and near(calA.error, calB.error, 1e-6)
            and near(Lr.ActiveFraction(lc, char), Lr.ActiveFraction(kc, char)),
            "calibration after the rolling window matches a recompute over the kept sessions")

        -- Assemble a save written before the rolling limit.
        local old = { key = "farmactive:" .. char, sessions = 0, chain = 0, span = 0,
                      cal = { xp = 0, chainXp = 0, mobs = {}, entries = {} } }
        local boundary = 1000 + 5 * 3000
        local before, after = {}, {}
        for _, e in ipairs(all) do
            if e.t < boundary then before[#before + 1] = e else after[#after + 1] = e end
        end
        for _, part in ipairs({ before, after }) do
            local st = R.FromEvents(part)
            local c = st.cells["farmactive:" .. char]
            old.sessions = old.sessions + c.sessions
            old.chain, old.span = old.chain + c.chain, old.span + c.span
            old.cal.xp, old.cal.chainXp = old.cal.xp + c.cal.xp, old.cal.chainXp + c.cal.chainXp
            for _, e in ipairs(c.cal.entries) do old.cal.entries[#old.cal.entries + 1] = e end
            for k, m in pairs(c.cal.mobs) do
                local t = old.cal.mobs[k]
                if not t then
                    t = { level = m.level, mob = m.mob, elite = m.elite, secs = 0, weighted = 0,
                          spawnSpacingYards = m.spawnSpacingYards }
                    old.cal.mobs[k] = t
                end
                t.secs, t.weighted = t.secs + m.secs, t.weighted + m.weighted
            end
        end
        local store = { events = {}, archivedCount = #all, archivedCells = { ["farmactive:" .. char] = old },
                        compactCarry = { farmOpen = {}, lastKill = {} } }
        H.Attach(store)
        local migrated = R.CopyCells(store.archivedCells)["farmactive:" .. char]
        H.Attach(store)
        H.Compact(store, 0, R)
        local compacted = R.FromEvents({}, store.archivedCells, store.compactCarry).cells["farmactive:" .. char]
        local twice = R.CopyCells(R.CopyCells(store.archivedCells))["farmactive:" .. char]
        ok(old.sessions == 25 and migrated and migrated.sessions == 20
            and deepEqual(migrated.cal.entries, a.cal.entries)
            and near(migrated.cal.xp, a.cal.xp, 1e-6) and near(migrated.span, a.span, 1e-6)
            and deepEqual(migrated, compacted) and deepEqual(migrated, twice)
            and deepEqual(migrated, store.archivedCells["farmactive:" .. char]),
            "migrating and compacting an older save keeps the latest sessions unchanged and is idempotent")

        local store2 = { events = {} }
        for _, e in ipairs(all) do store2.events[#store2.events + 1] = e end
        -- Leave the next session open during compaction.
        local nextEvents = makeSession(count + 1, 80, 150)
        for i = 1, 10 do store2.events[#store2.events + 1] = nextEvents[i] end
        H.Attach(store2)
        H.Compact(store2, #all + 5, R)
        H.Compact(store2, 2, R)
        local rest = {}
        for _, e in ipairs(store2.events) do rest[#rest + 1] = e end
        for i = 11, #nextEvents do rest[#rest + 1] = nextEvents[i] end
        local rolled = R.FromEvents(rest, store2.archivedCells, store2.compactCarry).cells["farmactive:" .. char]
        local fullEvents = {}
        append(fullEvents, all)
        append(fullEvents, nextEvents)
        local full = R.FromEvents(fullEvents).cells["farmactive:" .. char]
        ok(rolled.sessions == 20 and deepEqual(rolled, full),
            "repeated compaction across an open session preserves the rolling window")
    end

    ok(R.FARM_MAX_SESSIONS == Lr.FARM_MAX_SESSIONS and R.FARM_MAX_SESSIONS >= Lr.ACTIVE_MIN_SESSIONS,
        "stored and learned farming windows match")
end

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
