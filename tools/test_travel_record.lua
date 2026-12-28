-- Opt-in travel recorder: off by default, samples a followed leg, stores predictions.
-- Usage: lua5.1 tools/test_travel_record.lua <repo>

local REPO = arg[1] or "."
local ROOT = REPO .. "/Questmeister"
local failed, passed = 0, 0

local function ok(cond, name)
    if cond then
        passed = passed + 1
        io.write("PASS ", name, "\n")
    else
        failed = failed + 1
        io.write("FAIL ", name, "\n")
    end
end

local now = 100
function GetTime()
    return now
end
function time()
    return 1700000000 + math.floor(now)
end
function GetServerTime()
    return time()
end
local unitSpeed = 7
function GetUnitSpeed()
    return unitSpeed, unitSpeed, 0, 0
end
local buffs = {}
function UnitBuff(_, index)
    local buff = buffs[index]
    if not buff then
        return nil
    end
    return buff.name, nil, nil, nil, nil, nil, nil, nil, nil, buff.spellId
end
function IsMounted()
    return false
end
function IsFlying()
    return false
end
function IsSwimming()
    return false
end
function UnitOnTaxi()
    return false
end
function GetRealZoneText()
    return "Elwynn Forest"
end
function GetSubZoneText()
    return "Goldshire"
end
function GetZoneText()
    return "Elwynn Forest"
end

local tickers = {}
C_Timer = {
    NewTicker = function(interval, fn)
        local t = { interval = interval, fn = fn, cancelled = false }
        function t:Cancel()
            self.cancelled = true
        end
        tickers[#tickers + 1] = t
        return t
    end,
}

QUESTMEISTER_DB = {}
local QM = {
    db = function()
        return QUESTMEISTER_DB
    end,
    public = function(v)
        return v
    end,
}

local here = { map = 1429, x = 0.42, y = 0.65, wx = -9460, wy = 40, wi = 0 }
QM.NAV = {
    playerPos = function()
        return { map = here.map, x = here.x, y = here.y, wx = here.wx, wy = here.wy, wi = here.wi }
    end,
    fillWorld = function(p)
        if p and p.wx == nil then
            p.wx, p.wy, p.wi = here.wx, here.wy, here.wi
        end
    end,
    yards = function(a, b)
        if not (a and b and a.wx and b.wx) then
            return nil
        end
        local dx, dy = a.wx - b.wx, a.wy - b.wy
        return math.sqrt(dx * dx + dy * dy)
    end,
    minutes = function()
        return 3.3
    end,
    P = function() end,
    G = { st = nil },
    Route = {
        Left = function()
            return 1497, 1497 / 7
        end,
    },
}
QM.TravelTime = {
    Seconds = function()
        return 214
    end,
}

assert(loadfile(ROOT .. "/TravelRecord.lua"))("Questmeister", QM)
local Rec = QM.TravelRecord
ok(Rec ~= nil, "TravelRecord loads")
ok(Rec.On() == false, "recording is off by default")
ok(QUESTMEISTER_DB.travelRecord == nil or QUESTMEISTER_DB.travelRecord.on ~= true, "SavedVariables stay off until toggled")

Rec.Command("on")
ok(Rec.On() == true, "travelrec on turns recording on")
ok(#tickers == 1 and tickers[1].interval == 1, "a 1 s ticker starts when recording is on")

local stop = { map = 1429, x = 0.48, y = 0.42, wx = -9100, wy = 200, wi = 0, title = "Hogger", verb = "go" }
QM.NAV.G.st = {
    gen = 1,
    idx = 1,
    how = "roads",
    qid = 176,
    stops = { stop },
    legYards = 1497,
    route = { legs = { { yards = 1497 } }, at = { leg = 1, pt = 1 } },
}

Rec.Tick()
ok(Rec.Active() ~= nil, "a followed leg opens a record")
ok(Rec.Active().predYards == 1497, "the open leg stores the optimizer yards")
ok(Rec.Active().predSeconds == 214, "the open leg stores cached walk seconds")
ok(Rec.Active().legType == "roads", "the open leg stores the leg type")
ok(#Rec.Active().samples == 1, "leg start writes the first sample")

here.wx, here.wy = -9400, 60
here.x, here.y = 0.43, 0.63
now = 101
Rec.Tick()
ok(#Rec.Active().samples == 2, "the ticker appends a path sample")
ok(Rec.Active().samples[2].wx == -9400, "the sample stores converted world yards")
ok(Rec.Active().samples[2].zone == "Elwynn Forest", "the sample stores the zone")
ok(Rec.Active().samples[2].mounted == false, "the sample stores mount state")
ok(Rec.Active().samples[2].speed == 7, "the sample stores GetUnitSpeed")
ok(Rec.Active().samples[2].aura == "", "an unbuffed sample stores an empty aura code")

QM.NAV.G.st.reached = true
now = 220
here.wx, here.wy = -9100, 200
Rec.Tick()
ok(Rec.Active() == nil, "arrival closes the open leg")
local legs = QUESTMEISTER_DB.travelRecord.legs
ok(#legs == 1, "the arrived leg is saved")
ok(legs[1].outcome == "arrive", "arrival is recorded as arrive")
ok(legs[1].predYards == 1497 and legs[1].predSeconds == 214, "saved predictions stay with the leg")
ok(legs[1].elapsed and legs[1].elapsed > 100, "elapsed seconds cover the walk")
ok(legs[1].auraScan == true, "the arrived leg records that auras were scanned")
ok(legs[1].buffFrac == 0, "an unbuffed walk stores a zero buff fraction")
ok(legs[1].mountFrac == 0, "an unbuffed walk stores a zero mount fraction")
ok(legs[1].medianSpeed == 7, "the arrived leg stores the median observed speed")
ok(legs[1].predSpeed == 7, "the arrived leg stores the predicted speed basis")

-- A new route while a leg is open counts as a skip.
QM.NAV.G.st = {
    gen = 2, idx = 1, how = "direct", qid = 7,
    stops = { { map = 1429, x = 0.5, y = 0.5, wx = -9000, wy = 0, wi = 0, verb = "go" } },
    legYards = 400,
}
now = 221
Rec.Tick()
ok(Rec.Active() ~= nil and Rec.Active().predYards == 400, "a new route opens the next leg")
QM.NAV.G.st = nil
now = 230
Rec.Tick()
ok(#QUESTMEISTER_DB.travelRecord.legs == 2, "stopping the guide saves the open leg")
ok(QUESTMEISTER_DB.travelRecord.legs[2].outcome == "abandon", "a stopped guide is recorded as abandon")

-- Cap samples on a long leg.
Rec.ResetMemory()
QUESTMEISTER_DB.travelRecord.legs = {}
QUESTMEISTER_DB.travelRecord.nextId = 1
QM.NAV.G.st = {
    gen = 3, idx = 1, how = "roads",
    stops = { stop },
    legYards = 2000,
}
now = 300
Rec.Tick()
for i = 1, 120 do
    now = 300 + i
    here.wx = -9460 + i
    Rec.Tick()
end
ok(#Rec.Active().samples <= Rec.MAX_SAMPLES, "samples on one leg stay under the cap")

Rec.Command("off")
ok(Rec.On() == false, "travelrec off turns recording off")
ok(tickers[1].cancelled == true, "turning recording off cancels the ticker")

-- Aspect of the Cheetah is stored by spell ID, with a name fallback.
Rec.ResetMemory()
QUESTMEISTER_DB.travelRecord.legs = {}
QUESTMEISTER_DB.travelRecord.nextId = 1
QUESTMEISTER_DB.travelRecord.on = true
buffs = { { name = "Aspect of the Cheetah", spellId = 5118 } }
unitSpeed = 9.1
QM.NAV.G.st = {
    gen = 4, idx = 1, how = "roads",
    stops = { stop },
    legYards = 1497,
}
now = 400
Rec.Tick()
ok(Rec.Active() and Rec.Active().samples[1].aura == "cheetah", "Cheetah is stored from spell ID 5118")
buffs = { { name = "Aspect of the Pack" } }
now = 401
Rec.Tick()
ok(Rec.Active().samples[2].aura == "pack", "Pack is stored from the aura name when the ID is missing")
buffs = { { name = "Speed", spellId = 2379 } }
now = 402
Rec.Tick()
ok(Rec.Active().samples[3].aura == "potion", "spell ID 2379 stores the Swiftness Potion buff")
buffs = { { name = "Speed" } }
now = 402.5
Rec.Tick()
ok(Rec.Active().samples[4].aura == "", "the bare name Speed is not treated as a potion")
buffs = { { name = "Swiftness" } }
now = 402.7
Rec.Tick()
ok(Rec.Active().samples[5].aura == "", "the bare name Swiftness is not treated as a potion")
buffs = { { name = "Swiftness Potion" } }
now = 402.9
Rec.Tick()
ok(Rec.Active().samples[6].aura == "potion", "the name Swiftness Potion is stored")
QM.NAV.G.st.reached = true
now = 403
Rec.Tick()
local cheetah = QUESTMEISTER_DB.travelRecord.legs[1]
ok(cheetah and cheetah.buffFrac and cheetah.buffFrac > 0 and cheetah.buffFrac < 1, "a mixed buffed leg stores a partial buff fraction")
ok(cheetah.medianSpeed == 9.1, "a Cheetah leg stores the median buffed speed")
ok(cheetah.samples[4].aura == "" and cheetah.samples[5].aura == "", "bare Speed and Swiftness names stay untagged on the saved leg")

local slash = assert(io.open(ROOT .. "/Slash.lua", "rb")):read("*a")
ok(slash:match("travelrec %[on|off|clear%]"), "the unknown-command help line lists travelrec")

local src = assert(io.open(ROOT .. "/TravelRecord.lua", "rb")):read("*a")
ok(not src:match("OnUpdate"), "the recorder has no OnUpdate")
ok(src:match("C_Timer") and src:match("NewTicker"), "the recorder samples with a C_Timer ticker")

local toc = assert(io.open(ROOT .. "/Questmeister.toc", "rb")):read("*a")
ok(toc:match("TravelRecord%.lua\nSlash%.lua"), "the toc loads TravelRecord.lua before Slash.lua")

io.write(string.format("%d passed, %d failed\n", passed, failed))
if failed > 0 then
    os.exit(1)
end
