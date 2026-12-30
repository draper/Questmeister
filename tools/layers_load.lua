-- Loads the three-layer files into one QM table under plain Lua 5.1, in load order.
-- Core and Data files are in Questmeister.toc (after the legacy files), then the optimizer's Logic
-- files; the game edges (Data/Game.lua, Core/Boot.lua) are not loaded here: they need the client.
-- Usage: local load, FILES = dofile(REPO .. "/tools/layers_load.lua"); local QM = load(REPO)

local BASE_BEFORE = {
    "Core/Events.lua",
    "Core/Bus.lua",
    "Data/Races.lua",
    "Data/Entities.lua",
    "Data/Rates.lua",
    "Data/History.lua",
    "Data/GuideFavorData.lua",
    "Data/Sources/GuideFavor.lua",
    "Data/Gen/Manifest.lua",
    "Data/Gen/Lookups.lua",
}

local BASE_AFTER = {
    "Data/ItemStarts.lua",
    "Data/Sources/Own.lua",
    "Data/Sources/Player.lua",
    "Data/Data.lua",
    "Logic/Ask.lua",
    "Logic/Settings.lua",
    "Logic/Hidden.lua",
    "Logic/Eligible.lua",
    "Logic/Router.lua",
    "Logic/Render.lua",
    "Logic/Selection.lua",
    "Logic/Logic.lua",
    "Logic/Rules.lua",
    "Logic/Learn.lua",
    "Logic/Estimate.lua",
    "Logic/Bundles.lua",
    "Logic/Stall.lua",
    "Logic/Explain.lua",
    "Logic/Optimizer.lua",
}

-- These five Logic files are exercised by the layer tests only. They live under tools/layers and are
-- not part of the addon folder, so they are never packed or listed in the toc.
local function layerPath(repo, file)
    local own = repo .. "/Questmeister/" .. file
    local handle = io.open(own, "rb")
    if handle then
        handle:close()
        return own
    end
    return repo .. "/tools/layers/" .. file
end

local function loadList(repo, QM, list)
    for _, file in ipairs(list) do
        local chunk, err = loadfile(layerPath(repo, file))
        if not chunk then error(err, 2) end
        chunk("Questmeister", QM)
    end
end

local function load(repo, files)
    local QM = {}
    if files then
        loadList(repo, QM, files)
        return QM
    end
    loadList(repo, QM, BASE_BEFORE)
    local zones = QM.Data and QM.Data.Gen and QM.Data.Gen.Manifest and QM.Data.Gen.Manifest.zones or {}
    local shards = {}
    for _, z in ipairs(zones) do shards[#shards + 1] = "Data/Gen/Zone_" .. tostring(z) .. ".lua" end
    loadList(repo, QM, shards)
    loadList(repo, QM, BASE_AFTER)
    return QM
end

local FILES = {}
for _, f in ipairs(BASE_BEFORE) do FILES[#FILES + 1] = f end
for _, f in ipairs(BASE_AFTER) do FILES[#FILES + 1] = f end

return load, FILES
