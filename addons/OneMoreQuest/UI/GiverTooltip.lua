local _, ns = ...

-- What a creature is to the quests as a giver and a taker: the quests it gives that the player can pick up now, and
-- the quests of the log it takes back that are ready to hand in. Questie's creature tooltips say both; StarterTooltip
-- draws them, with the quests its drops start.
local GiverTooltip = {}
ns.GiverTooltip = GiverTooltip

---@return boolean isTold Who gives a quest may be told (Spoilers' "pickup": always, once the giver was met, never), as
---the map's "!" tells it
local function isGiverTold(questId, npcId)
    if not ns.Spoilers.isActive() then
        return true
    end
    local choice = ns.Spoilers.get("pickup", questId)
    if choice == "none" then
        return false
    end
    return choice ~= "met" or ns.Spoilers.hasMet(npcId)
end

---@return boolean isTold Who takes a quest back may be told (Spoilers' "turnIn": shown, once met, hidden)
local function isTakerTold(questId, npcId)
    if not ns.Spoilers.isActive() then
        return true
    end
    local choice = ns.Spoilers.get("turnIn", questId)
    if choice == "hidden" then
        return false
    end
    return choice ~= "met" or ns.Spoilers.hasMet(npcId)
end

---@return boolean isKept The quest is not one of the low-level quests the settings leave out ("Show low-level
---quests": the Available list's and the map's rule), for a giver's quests and a drop's alike
function GiverTooltip.isLevelKept(questId, player)
    return ns.settings.shouldShowLowLevel or not ns.Availability.isLowLevel(questId, player)
end

---@return boolean isOffered The player can pick the quest up now, and it is not a low-level quest left out
local function isOffered(questId, player)
    return ns.Availability.isEligible(questId, player) and GiverTooltip.isLevelKept(questId, player)
end

---@param player table? The character as Availability describes them, when the caller has it already
---@return number[] questIds The quests a creature gives that the player can pick up now, as far as the spoiler choices
---let them be told
function GiverTooltip.composeGiven(npcId, player)
    local questIds = {}
    if not npcId then
        return questIds
    end
    player = player or ns.Availability.getPlayer()
    for _, questId in ipairs(ns.Availability.getGivenQuestIds(npcId)) do
        if isOffered(questId, player) and isGiverTold(questId, npcId) then
            questIds[#questIds + 1] = questId
        end
    end
    return questIds
end

---@return boolean isReady The quest is in the log and ready to hand in
local function isReadyToHandIn(questId)
    return ns.QuestState.isInLog(questId) and ns.QuestState.getQuest(questId).isComplete
end

---@return number[] questIds The quests of the log, ready to hand in, that this creature takes back. Read from the
---index's list of what the creature takes (most creatures take nothing: their tooltips ask nothing of the log), which
---leaves out a taker of the other faction as the map's "?" does.
function GiverTooltip.composeTurnIns(npcId)
    local questIds = {}
    if not npcId then
        return questIds
    end
    for _, questId in ipairs(ns.Availability.getTakenQuestIds(npcId)) do
        if isReadyToHandIn(questId) and isTakerTold(questId, npcId) then
            questIds[#questIds + 1] = questId
        end
    end
    return questIds
end
