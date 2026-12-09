local _, ns = ...

-- What a person is to the quests as a giver and a taker: the quests they have for the player now, as their "!" does,
-- and the quests of the log they take back that are ready to hand in. Questie's creature tooltips say both;
-- StarterTooltip draws them, with the quests a creature's drops start.
local GiverTooltip = {}
ns.GiverTooltip = GiverTooltip

-- What the people of the player's zone offer: [npcId] = the quests to pick up from them now, worked out once for the
-- zone and again only when what is offered changes (Availability.getChangeKey) or what may be told of it (a spoiler
-- choice, a giver met: Spoilers.getKey), so a hover is one lookup.
local offersKey, offersByNpc
local NO_QUESTS = {} -- (what a person with nothing to offer gets: to read only)

---@return boolean isOffered A quest of the zone's list is to be had from a person now: nothing holds it back, and the
---player chose to be told of it (Spoilers: every quest to pick up, those whose giver was met, none)
local function isOfferedNow(quest, spoilers)
    return quest.startType == "npc"
        and not quest.availableAtLevel
        and not quest.blocker
        and not quest.isHandedInHere
        and ns.MapMarks.isGiverQuestShown(spoilers, quest.questId)
end

local function addOffer(npcId, questId)
    local questIds = offersByNpc[npcId] or {}
    offersByNpc[npcId] = questIds
    questIds[#questIds + 1] = questId
end

local function composeOffers(zoneId)
    offersByNpc = {}
    local spoilers = ns.MapMarks.getSpoilers(true)
    for _, quest in ipairs((ns.Availability.getQuests(zoneId, { shouldShowLowLevel = true }))) do
        local startedBy = isOfferedNow(quest, spoilers) and ns.Database.getQuestField(quest.questId, "startedBy")
        for _, starterId in ipairs(startedBy and startedBy[1] or {}) do
            -- (not a giver of the other faction, who will not talk to the player: a quest of both factions names
            -- one on each side)
            if ns.Database.isNpcFriendly(starterId) then
                addOffer(starterId, quest.questId)
            end
        end
    end
end

---@return number[] questIds The quests a person of the player's zone has for them now, low-level ones too (grey, as
---their difficulty is); as the map's "!" offers them. To read only.
function GiverTooltip.composeGiven(npcId)
    local zoneId = ns.Model.getPlayer().zoneId
    if not npcId or not zoneId then
        return NO_QUESTS
    end
    local key = ns.Availability.getChangeKey() .. ":" .. ns.Spoilers.getKey() .. ":" .. zoneId
    if key ~= offersKey then
        offersKey = key
        composeOffers(zoneId)
    end
    return offersByNpc[npcId] or NO_QUESTS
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

---@return boolean isReady The quest is in the log and ready to hand in
local function isReadyToHandIn(questId)
    local quest = ns.QuestState.isInLog(questId) and ns.QuestState.getQuest(questId)
    return quest and quest.isComplete == true or false
end

---@return number[] questIds The quests of the log, ready to hand in, that this person takes back. Read from the
---index's list of what each person takes (most take nothing: their tooltips ask nothing of the log), which leaves out
---a taker of the other faction as the map's "?" does.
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
