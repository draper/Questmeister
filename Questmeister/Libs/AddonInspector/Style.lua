-- Addon Inspector style tokens. Data only; Robin owns every value here.
-- Taken from Robin's visual design page (raw addon panel, ship mode).
local lib = AddonInspectorLib
if not lib or lib.loadingMinor ~= 1 then return end

lib.Style = {
    color = {
        rim     = { 0.529, 0.800, 1.000, 1 },      -- #87CCFF
        rimHi   = { 0.745, 0.925, 1.000, 1 },      -- #BEECFF
        rimLo   = { 0.314, 0.667, 0.902, 1 },      -- #50AAE6
        body    = { 0.024, 0.043, 0.094, 0.94 },   -- #060B18 at 0.94
        plate   = { 0.043, 0.090, 0.188, 1 },      -- #0B1730
        plateHi = { 0.071, 0.145, 0.290, 1 },      -- #12254A
        well    = { 0.016, 0.031, 0.071, 0.97 },   -- #040812
        zone    = { 0.016, 0.031, 0.071, 0.72 },   -- rgba(4,8,18,0.72)
        line    = { 0.529, 0.800, 1.000, 0.16 },
        line2   = { 0.529, 0.800, 1.000, 0.30 },
        text    = { 0.918, 0.965, 1.000, 1 },      -- #EAF6FF
        text2   = { 0.663, 0.753, 0.839, 1 },      -- #A9C0D6
        text3   = { 0.459, 0.565, 0.675, 1 },      -- #7590AC
        probe   = { 0.435, 0.949, 0.812, 1 },      -- #6FF2CF mint: live and declared signals only
        err     = { 1.000, 0.290, 0.290, 1 },      -- #FF4A4A
        sel     = { 0.529, 0.800, 1.000, 0.18 },
        hov     = { 0.529, 0.800, 1.000, 0.09 },
        pickFill = { 0.529, 0.800, 1.000, 0.12 },
    },
    font = {
        ui = "Fonts\\FRIZQT__.TTF",
        mono = "Fonts\\ARIALN.TTF",   -- stock fallback until a mono font file is verified in the client
    },
    size = {
        gap = 6, row = 24, button = 36, header = 48, footer = 24,
        panelW = 1120, panelH = 760, keyW = 132,
        reportW = 520, reportH = 430,
    },
    -- Optional host media (no new texture files ship with the library)
    ring = nil,
}
