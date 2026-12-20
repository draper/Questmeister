-- Logic/Hidden.lua: the quests the player hid, and hide and unhide.
local _, QM = ...
local Logic = QM.Logic or {}
QM.Logic = Logic

local Hidden = { ids = {} }
Logic.Hidden = Hidden

function Hidden.Is(questId)
    return Hidden.ids[questId] == true
end

local function list()
    local ids = {}
    for id in pairs(Hidden.ids) do ids[#ids + 1] = id end
    table.sort(ids)
    return { questIds = ids }
end

function Hidden.Start(port)
    port.Subscribe("QuestHide", function(ref)
        if not QM.Entities.Check("QuestRef", ref) then
            port.Publish("QuestHidden", QM.Entities.Fail("bad-request"))
            return
        end
        Hidden.ids[ref.questId] = true
        port.Publish("QuestHidden", list())
    end)
    port.Subscribe("QuestUnhideAll", function()
        Hidden.ids = {}
        port.Publish("QuestHidden", list())
    end)
end
