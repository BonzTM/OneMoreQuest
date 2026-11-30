local _, ns = ...

-- Quests the player hid themselves ("Hide this quest", on a quest to pick up in the list or on the map), for the
-- whole account: settings.hiddenQuestIds[questId] = true. The settings' Hidden quests list brings each one back.
local QuestHiding = {}
ns.QuestHiding = QuestHiding

---@return boolean isHidden The player hid the quest
function QuestHiding.isHidden(questId)
    local hidden = ns.settings.hiddenQuestIds
    return type(hidden) == "table" and hidden[questId] == true
end

---Whether a quest can be picked up is worked out again, and everything that lists or marks quests drawn again.
local function applyHiding()
    ns.Availability.invalidate()
    ns.queueRefresh()
    if ns.Log and ns.Log.refresh then
        ns.Log.refresh()
    end
end

function QuestHiding.hide(questId)
    if type(ns.settings.hiddenQuestIds) ~= "table" then
        ns.settings.hiddenQuestIds = {} -- (or a damaged saved file's: started afresh)
    end
    ns.settings.hiddenQuestIds[questId] = true
    applyHiding()
    ns.print(
        ns.L(
            "%s hidden. Settings, Quests to pick up, Hidden quests brings it back.",
            ns.QuestText.getQuestName(questId) or tostring(questId)
        )
    )
end

function QuestHiding.unhide(questId)
    if type(ns.settings.hiddenQuestIds) == "table" then
        ns.settings.hiddenQuestIds[questId] = nil
    end
    applyHiding()
end

---@return { questId: number, title: string, zoneName: string? }[] quests The quests the player hid, by title
function QuestHiding.getHidden()
    local quests = {}
    for questId in pairs(type(ns.settings.hiddenQuestIds) == "table" and ns.settings.hiddenQuestIds or {}) do
        local places = ns.Location.getStarterPlaces(questId)
        local zoneId = places and places[1] and places[1].zoneId
        quests[#quests + 1] = {
            questId = questId,
            title = ns.QuestText.getQuestName(questId) or ("Quest " .. questId),
            zoneName = zoneId and ns.Database.getZoneName(zoneId) or nil,
        }
    end
    table.sort(quests, function(first, second)
        return first.title < second.title
    end)
    return quests
end
