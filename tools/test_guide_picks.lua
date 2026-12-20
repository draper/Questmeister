-- Guide favor rows: only questId, levelBand and favor; the public table ships populated.
-- Usage: lua5.1 tools/<this file> <repo>

local REPO = arg[1] or "."
local passed, failed = 0, 0
local function ok(cond, name)
    if cond then passed = passed + 1 io.write("PASS ", name, "\n")
    else failed = failed + 1 io.write("FAIL ", name, "\n") end
end
local load = dofile(REPO .. "/tools/layers_load.lua")
local QM = load(REPO)
local E, Bus = QM.Entities, QM.Bus

local F, D = QM.Data.GuideFavor, QM.Data.Port

-- The public table ships populated; every row has only the three fields and loads cleanly.
ok(type(QM.Data.GuideFavorData.rows) == "table" and #QM.Data.GuideFavorData.rows > 0, "public guide favor table ships populated")
local kept, refused = F.Load(QM.Data.GuideFavorData, "public")
ok(kept == #QM.Data.GuideFavorData.rows and refused == 0, "every shipped row loads, none refused (" .. kept .. "/" .. refused .. ")")
local shapeOk, favors = true, {}
for _, row in ipairs(F.rows) do
    local n = 0
    for k in pairs(row) do n = n + 1 end
    if n ~= 3 or not E.Check("GuideFavor", row) then shapeOk = false end
    favors[row.favor] = (favors[row.favor] or 0) + 1
end
ok(shapeOk, "every shipped row has only questId, levelBand and favor")
ok((favors.both or 0) > 0 and (favors.one or 0) > 0 and (favors.absent or 0) > 0, "shipped rows include both, one and absent")
-- An empty table still loads as zero rows.
kept, refused = F.Load({ rows = {} }, "public")
ok(kept == 0 and refused == 0 and F.Favor(176, 12) == "none", "empty table: every quest has favor none")

-- Exactly three fields per row; anything else is refused.
kept, refused = F.Load({ rows = {
    { questId = 176, levelBand = "11-15", favor = "both" },
    { questId = 176, levelBand = "16-20", favor = "one" },
    { questId = 33, levelBand = "1-5", favor = "skipped" },
    { questId = 40, levelBand = "6-10", favor = "both", step = 12 },
    { questId = 41, levelBand = "6-10", favor = "both", text = "Go to the inn" },
    { questId = 42, levelBand = "6-10", favor = "both", x = 0.4, y = 0.5 },
    { questId = 43, levelBand = "6-10", favor = "often" },
    { questId = 44, levelBand = "10-6", favor = "one" },
    { questId = -1, levelBand = "1-5", favor = "one" },
} }, "private")
ok(kept == 3 and refused == 6, "three good rows kept, six refused (" .. kept .. "/" .. refused .. ")")
ok(F.source == "private", "source recorded")
for _, row in ipairs(F.rows) do
    local n = 0
    for k in pairs(row) do n = n + 1 end
    ok(n == 3 and row.questId and row.levelBand and row.favor and E.Check("GuideFavor", row), "row " .. row.questId .. " has only the three fields")
end
ok(F.Favor(176, 12) == "both" and F.Favor(176, 18) == "one" and F.Favor(176, 30) == "none", "favor by level band")
ok(F.Favor(33, 3) == "skipped" and F.Favor(999, 3) == "none", "skipped and unknown quests")
ok(not E.Check("GuideFavor", { questId = 1, levelBand = "1-5", favor = "both", note = "x" }), "shape refuses a fourth field")
ok(not E.Check("GuideFavor", { questId = 1, levelBand = "five", favor = "both" }), "shape refuses a bad band")

-- A plain list loads too.
kept = F.Load({ { questId = 7, levelBand = "1-5", favor = "one" } })
ok(kept == 1 and F.Favor(7, 2) == "one", "plain list of rows loads")

-- Over the bus: GuidePicksRead -> GuidePicksLoaded with only the three fields per row.
Bus.Reset()
Bus.validate = function(e, p) if e.payload and p ~= nil then return E.Check(e.payload, p) end return true end
D.Start({ store = {} })
F.Load({ rows = { { questId = 176, levelBand = "11-15", favor = "both" }, { questId = 177, levelBand = "16-20", favor = "one" } } }, "private")
local got
Bus.Subscribe("Logic", "GuidePicksLoaded", function(p) got = p end)
Bus.Publish("Logic", "GuidePicksRead", { questIds = { 176, 177 }, level = 13, requestId = 5 })
ok(got and got.ok and got.requestId == 5 and #got.rows == 1 and got.rows[1].questId == 176, "GuidePicksRead returns the rows for the level")
Bus.Publish("Logic", "GuidePicksRead", {})
ok(got and #got.rows == 2, "GuidePicksRead with no filter returns every row")
ok(Bus.errors == 0, "no handler errors (" .. tostring(Bus.lastError) .. ")")
local changed
Bus.Subscribe("Logic", "SourceChanged", function(p) changed = p end)
D.LoadFavor({ rows = {} }, "public")
ok(changed and changed.source == "guideFavor" and changed.rows == 0, "loading a table announces SourceChanged")

io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
