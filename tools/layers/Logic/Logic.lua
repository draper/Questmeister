-- Logic/Logic.lua: starts the Logic layer on the bus. Loaded last of the Logic files.
local _, QM = ...
local Logic = QM.Logic or {}
QM.Logic = Logic

function Logic.Start(bus)
    local port = bus.Port("Logic")
    Logic.port = port
    Logic.Settings.Start(port)
    Logic.Hidden.Start(port)
    Logic.Selection.Start(port)
    return port
end
