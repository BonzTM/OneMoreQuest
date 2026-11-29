-- An addon working with OneMoreQuest through its public API (docs/API.md), to copy from. It does two things:
--   gives OneMoreQuest prices: a small price list of its own, as an integration of the kind "prices", listed in
--   OneMoreQuest's settings (Integrations) with a switch;
--   reads and hears OneMoreQuest: when a quest is put in focus, it says in chat which, and how far along it is.
-- Not shipped: OneMoreQuest's simulator loads it (sim/scenarios/public-api.lua) so the documented way keeps working.
local addonName = ...

-- The price list, in copper: what an auction addon would know from its scans
local PRICES = {
    [2589] = 25, -- Linen Cloth
    [2592] = 110, -- Wool Cloth
    [4306] = 180, -- Silk Cloth
}

local integration = {
    id = addonName, -- the addon's folder name (an addon registering itself needs no "by")
    label = "OneMoreQuest example",
    about = "Prices from its own small list.",
    providers = {
        prices = {
            -- Its price of an item in copper; nil for an item it does not know (the next addon is asked)
            getPrice = function(itemId)
                return PRICES[itemId]
            end,
        },
    },
}

---Says in chat which quest is in focus, and how many of its objectives are done.
local function sayFocus(api, questId)
    local quest = questId and api.GetQuest(questId)
    if not quest then
        return
    end
    local done = 0
    for _, objective in ipairs(quest.objectives) do
        done = done + (objective.isDone and 1 or 0)
    end
    print(string.format("In focus: %s (%d of %d done)", quest.title, done, #quest.objectives))
end

---Registers, and listens, once OneMoreQuest is there. A refusal says why (a mistake of this file's).
local function start()
    -- Its own interface, named: its listeners' errors say they are this addon's (OneMoreQuest is ready by now)
    local api = OneMoreQuestAPI.GetInterface(1, addonName)
    local isTaken, why = api.RegisterIntegration(integration)
    if not isTaken then
        print(addonName .. ": " .. tostring(why))
    end
    api.On("FOCUS_CHANGED", function(questId)
        sayFocus(api, questId)
    end)
end

-- OneMoreQuest's waiting list: start is called once OneMoreQuest is ready (at login, or at once
-- when this addon loads later), whichever of the two loads first; never without OneMoreQuest
OneMoreQuestPending = OneMoreQuestPending or {}
table.insert(OneMoreQuestPending, start)
