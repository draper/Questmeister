-- Logic/Ask.lua: ask the Data layer one question through the bus and get the answer back.
-- Delivery is synchronous, so the result arrives before Publish returns.
local _, QM = ...
local Logic = QM.Logic or {}
QM.Logic = Logic

local nextId = 0

-- Publishes request and returns the matching result payload, or a failed result:
-- "dropped" when the depth guard stopped the request, "source-loading" when nothing answered.
function Logic.Ask(port, request, result, payload)
    payload = payload or {}
    if payload.requestId == nil then
        nextId = nextId + 1
        payload.requestId = "logic:" .. nextId
    end
    local answer
    local token = port.Subscribe(result, function(p)
        if p.requestId == payload.requestId then answer = p end
    end)
    local delivered, why = port.Publish(request, payload)
    port.Unsubscribe(token)
    if not delivered then return QM.Entities.Fail(why) end
    return answer or QM.Entities.Fail("source-loading")
end
