-- Attunement table against the compiled quest tables (Data/Gen).
-- Every verified attunement row must exist in the compiled data with the same faction, and its
-- prerequisites must agree with the step order. The audited conflicts are pinned so a data change
-- that reopens one fails here.
-- Usage: lua5.1 tools/test_attunement_data.lua [repo]
local REPO = arg[1] or "."
local passed, failed = 0, 0
local function ok(cond, name)
    if cond then passed = passed + 1; io.write("PASS ", name, "\n")
    else failed = failed + 1; io.write("FAIL ", name, "\n") end
end

local load = dofile(REPO .. "/tools/layers_load.lua")
local QM = load(REPO)
UnitFactionGroup = function() return "Alliance" end
QUESTMEISTER_DB = { settings = {} }
local chunk = assert(loadfile(REPO .. "/Questmeister/Attunements.lua"))
chunk("Questmeister", QM)
local AT, Own, Rules = QM.Attune, QM.Data.Own, QM.Logic.Rules
local T = QM_ATTUNEMENTS

local function set(list)
    local s = {}
    for _, v in ipairs(list or {}) do s[v] = true end
    return s
end
local function facts(q) return Own.Facts(q) end

-- Verified rows: present in the compiled data, same faction, prerequisites match the step order.
local verified, bad = 0, {}
for q, e in pairs(T) do
    if e.verified == true then
        verified = verified + 1
        local f = facts(q)
        if not f then
            bad[#bad + 1] = q .. " missing from Data/Gen"
        else
            local want = (e.faction == "B") and "AH" or e.faction
            if f.faction ~= want then
                bad[#bad + 1] = q .. " faction " .. tostring(f.faction) .. " vs " .. tostring(e.faction)
            end
            local s = AT.stepNum(e.step)
            for _, p in ipairs(f.prereqsAll or {}) do
                local pe = T[p]
                local ps = pe and pe.chain == e.chain and AT.stepNum(pe.step)
                if s and ps and ps >= s then
                    bad[#bad + 1] = q .. " step " .. s .. " is not after prerequisite " .. p .. " step " .. ps
                end
            end
        end
    end
end
ok(verified == 60, "60 verified attunement rows (" .. verified .. ")")
ok(#bad == 0, "every verified row matches Data/Gen faction and step order" .. (#bad > 0 and (": " .. table.concat(bad, "; ")) or ""))

-- No attunement quest may require two quests that exclude each other.
local clash = {}
for q in pairs(T) do
    local f = facts(q)
    if f then
        local pre = set(f.prereqsAll)
        for p in pairs(pre) do
            local pf = facts(p)
            for _, x in ipairs(pf and pf.exclusive or {}) do
                if pre[x] then clash[#clash + 1] = q .. " needs both " .. p .. " and " .. x end
            end
        end
    end
end
ok(#clash == 0, "no attunement quest needs two mutually exclusive quests" .. (#clash > 0 and (": " .. table.concat(clash, "; ")) or ""))

-- Dalaran key chain: levels and prerequisites as compiled.
local dal = {
    [92432] = { 33, 30 }, [92458] = { 33, 24 }, [92457] = { 33, 24 }, [92459] = { 33, 24 },
    [544] = { 33, 30 }, [545] = { 35, 30 }, [93680] = { 33, 30 }, [92434] = { 34, 30 },
    [96984] = { 33, 24 }, [97287] = { 33, 24 },
}
for q, lv in pairs(dal) do
    local f = facts(q)
    ok(f and f.level == lv[1] and f.requiredLevel == lv[2], "Dalaran " .. q .. " level " .. lv[1] .. " minimum " .. lv[2])
end
local function prereqs(q) local f = facts(q); return table.concat(f and f.prereqsAll or {}, ",") end
ok(prereqs(92459) == "92458", "Alliance Friend of the Kirin Tor (92459) needs only 92458 (" .. prereqs(92459) .. ")")
ok(prereqs(97287) == "96984", "Horde Shrewd Negotiations (97287) needs only 96984 (" .. prereqs(97287) .. ")")
local function rstate(level, done) return { level = level, completed = done, inLog = {}, hidden = {} } end
ok(Rules.Check(facts(92459), rstate(30, {}), Rules.defaults) == false, "92459 is not offered before 92458 is done")
ok(Rules.Check(facts(92459), rstate(30, { [92458] = true }), Rules.defaults) == true, "92459 is offered once 92458 is done")
ok(Rules.Check(facts(97287), rstate(30, {}), Rules.defaults) == false, "97287 is not offered before 96984 is done")
ok(Rules.Check(facts(97287), rstate(30, { [96984] = true }), Rules.defaults) == true, "97287 is offered once 96984 is done")

-- Seal of Ascension: one giver and turn-in NPC in the compiled data, no map spot (instance quest).
for _, q in ipairs({ 4742, 4743 }) do
    local f = facts(q)
    ok(f and f.faction == "AH" and f.level == 60 and f.requiredLevel == 57, q .. " Seal of Ascension: both factions, level 60, minimum 57")
end
ok(prereqs(4743) == "4742" and prereqs(4742) == "", "Seal of Ascension: 4743 follows 4742")

-- Scholomance key, Horde: 5511 follows 5804 and is turned in at the same NPC it is given by.
local f5511 = facts(5511)
ok(f5511 and f5511.faction == "H" and prereqs(5511) == "5804" and f5511.requiredLevel == 55, "5511 Horde, follows 5804, minimum 55")
ok(f5511 and f5511.giver and f5511.turnIn and f5511.giver.actor == f5511.turnIn.actor, "5511 giver and turn-in are one NPC in the compiled data")

-- Onyxia, Horde: no source records a prerequisite link from 98325 to 4903.
ok(prereqs(4903) == "" and prereqs(98325) == "", "98325 and 4903 have no recorded prerequisite link")
ok(prereqs(4941) == "4903", "4941 follows 4903")
ok(T[98325].step == 1 and T[4903].step == 2, "98325 stays step 1 and 4903 step 2 of the Horde Onyxia chain")

-- Unverified rows never show. Rows absent from the compiled data are listed as known gaps.
local unverified = { 7848, 7487, 7761, 9121, 9122, 9123, 96265, 96266, 97252 }
local absent = {}
for _, q in ipairs(unverified) do
    ok(T[q] and T[q].verified == false and AT.entry(q) == nil, q .. " stays unverified and hidden")
    if not facts(q) then absent[#absent + 1] = q end
end
ok(table.concat(absent, ",") == "7487,96265,96266,97252",
    "known gaps: quests missing from Data/Gen are 7487,96265,96266,97252 (" .. table.concat(absent, ",") .. ")")

io.write(string.format("%d passed, %d failed\n", passed, failed))
if failed > 0 then os.exit(1) end
