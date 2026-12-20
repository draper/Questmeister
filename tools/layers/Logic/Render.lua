-- Logic/Render.lua: render-ready entities, with every value already formatted.
local _, QM = ...
local Logic = QM.Logic or {}
QM.Logic = Logic

local Render = {}
Logic.Render = Render

-- 1240 -> "1,240"
function Render.Number(n)
    local s = tostring(math.floor(n + 0.5))
    local out
    repeat
        s, out = s:gsub("^(%d+)(%d%d%d)", "%1,%2")
    until out == 0
    return s
end

function Render.Lane(state)
    if not (state and state.inLog) then return "pickup" end
    return state.complete and "turnin" or "questing"
end

-- One QuestRow for a quest, its log state and the chosen route, if any.
function Render.Row(quest, state, route)
    local text
    if route and route.yards then
        text = Render.Number(route.yards) .. " yd  \194\183  " .. string.format("%.1f min", route.minutes)
    end
    return {
        questId = quest.id,
        title = quest.name,
        level = quest.level,
        lane = Render.Lane(state),
        text = text,
        colour = "normal",
        location = route and { uiMapId = route.aim.uiMapId, x = route.aim.x, y = route.aim.y } or nil,
    }
end
