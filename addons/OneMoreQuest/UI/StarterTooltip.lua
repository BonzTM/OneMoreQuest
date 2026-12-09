local _, ns = ...

-- The quests a creature or an item starts or ends, on their tooltips, as Questie's say them. A creature's names the
-- quests of the log it takes back ("?"), the quests it gives and those an item it drops would start ("!"): only those
-- the player can pick up now (GiverTooltip, and the drops here). An item's names the quest it starts (the game says
-- only "This Item Begins a Quest"). Each quest is one line, as quests are listed in every tooltip
-- (QuestTooltip.addListed): a "!" or "?" in its kind's colour, its level and title, the experience at the right.
local StarterTooltip = {}
ns.StarterTooltip = StarterTooltip

---@return string title "[23] A Furbolg's Last Words", or the title alone when the database knows no level
local function composeTitle(questId)
    local level = ns.Database.getQuestField(questId, "questLevel") or 0
    local name = ns.QuestText.getTitle(questId, ns.Database.getQuestField(questId, "name") or ("Quest " .. questId))
    if type(level) ~= "number" or level <= 0 then
        return name
    end
    return string.format("[%d] %s", level, name)
end

---Adds one quest's line, as every listed quest (QuestTooltip.addListed).
---@param kind string "offer" (a "!") or "turnIn" (a "?")
local function addQuestLine(tooltip, questId, kind)
    ns.QuestTooltip.addListed(tooltip, composeTitle(questId), questId, kind)
end

---@return boolean isSeen One of the items a quest starts from has dropped for the player: from this creature, or
---from any when npcId is nil
local function hasSeenStartItem(questId, npcId)
    for _, itemId in ipairs(ns.Location.getStartItemIds(questId)) do
        if ns.Spoilers.hasSeenDrop(itemId, npcId) then
            return true
        end
    end
    return false
end

---@return boolean isTold Where a quest is picked up may be told (Spoilers' "pickup": always, once its starter was
---met, never). A quest from a drop counts as met once its item dropped, or once this creature was killed, as the
---map's "!" counts it. This is the "pickup" choice alone: a kill does not yet say what the creature drops, which
---the "drops" choice decides after it (isDropStartTold: in Explorer, the item must have dropped from this creature).
local function isPickupTold(questId, npcId)
    local choice = ns.Spoilers.get("pickup", questId)
    if choice == "none" then
        return false
    end
    return choice ~= "met" or hasSeenStartItem(questId, nil) or ns.Spoilers.hasKilled(npcId)
end

---@return boolean isTold That a creature drops the item a quest starts from may be told: where the quest is picked
---up may be ("pickup"), and who drops what ("drops": in Explorer, once the player saw it drop from this creature)
local function isDropStartTold(questId, npcId)
    if not ns.Spoilers.isActive() then
        return true
    end
    if not isPickupTold(questId, npcId) then
        return false
    end
    local choice = ns.Spoilers.get("drops", questId)
    if choice == "chances" or choice == "names" then
        return true
    end
    return choice == "found" and hasSeenStartItem(questId, npcId)
end

---@return boolean isTold Which quest an item starts may be told: where quests are picked up may be, and, where that
---waits for the starter to be met, the item has dropped for the player or is in the bags (not one only linked in
---chat or seen at the auction house)
local function isItemStartTold(questId, itemId)
    if not ns.Spoilers.isActive() then
        return true
    end
    local choice = ns.Spoilers.get("pickup", questId)
    if choice == "none" then
        return false
    end
    return choice ~= "met" or ns.Spoilers.hasSeenDrop(itemId) or ns.QuestState.peekItemCount(itemId) ~= 0
end

---@return boolean isOffered A quest from a drop can be picked up now, and is not a low-level quest the settings leave
---out ("Include low-level quests"), as the map's "!" leaves it out
local function isDropStartOffered(questId, player)
    if not ns.Availability.isDropStartOpen(questId, player) then
        return false
    end
    return ns.settings.shouldShowLowLevel or not ns.Availability.isLowLevel(questId, player)
end

---@param player table? The character as Availability describes them, when the caller has it already
---@return number[] questIds The quests an item a creature drops would start, that the player can pick up now
function StarterTooltip.composeCreature(npcId, player)
    local questIds = {}
    if not npcId then
        return questIds
    end
    player = player or ns.Availability.getPlayer()
    for _, questId in ipairs(ns.Availability.getDropStartedQuestIds(npcId)) do
        if isDropStartOffered(questId, player) and isDropStartTold(questId, npcId) then
            questIds[#questIds + 1] = questId
        end
    end
    return questIds
end

---@return { questId: number, kind: string }[] lines What a creature's tooltip says of its quests, in order: the
---quests to hand in to it ("turnIn"), then those it gives, then those its drops start ("offer"); each quest once
function StarterTooltip.composeCreatureLines(npcId)
    local lines, isListed = {}, {}
    local function add(questIds, kind)
        for _, questId in ipairs(questIds) do
            if not isListed[questId] then
                isListed[questId], lines[#lines + 1] = true, { questId = questId, kind = kind }
            end
        end
    end
    add(ns.GiverTooltip.composeTurnIns(npcId), "turnIn")
    add(ns.GiverTooltip.composeGiven(npcId), "offer")
    add(StarterTooltip.composeCreature(npcId), "offer")
    return lines
end

---@return boolean isListed The creature is named for a quest: one it takes back, gives, or drops the start of. Most
---creatures are in none of the lists: their tooltips stop here, with nothing read or made.
local function hasQuestsListed(npcId)
    return #ns.Availability.getTakenQuestIds(npcId) > 0
        or #ns.Availability.getDropStartedQuestIds(npcId) > 0
        or #ns.GiverTooltip.composeGiven(npcId) > 0
end

---Adds what a creature is to the quests as a giver and a taker, and the quests its drops start, to its tooltip.
---@return boolean isAdded It has one at least
function StarterTooltip.addCreatureLines(tooltip, npcId)
    if not npcId or not hasQuestsListed(npcId) then
        return false
    end
    local lines = StarterTooltip.composeCreatureLines(npcId)
    if #lines == 0 then
        return false
    end
    tooltip:AddLine(" ")
    for _, line in ipairs(lines) do
        addQuestLine(tooltip, line.questId, line.kind)
    end
    tooltip:Show() -- to fit the new lines
    return true
end

---@return boolean isNamed The quest an item starts is one to name on it: a quest of this character's (in the game,
---for their race and class, of a kind the settings keep: Availability's rule), neither handed in nor in the log
---already, where the log itself shows it. A level or an earlier quest still missing does not hold it back: the item
---is in hand, and what it starts is worth knowing before the quest can be taken.
local function isItemQuestNamed(questId)
    if ns.QuestState.isTurnedIn(questId) or ns.QuestState.isInLog(questId) then
        return false
    end
    return ns.Availability.isForCharacter(questId, ns.Availability.getPlayer())
end

---@return number? questId The quest an item starts, when it is one to name (isItemQuestNamed) and the spoiler choices
---do not hold it back
function StarterTooltip.getItemQuestId(itemId)
    local questId = ns.Database.getItemField(itemId, "startQuest")
    if type(questId) ~= "number" or questId <= 0 or not isItemQuestNamed(questId) then
        return nil
    end
    return isItemStartTold(questId, itemId) and questId or nil
end

---Adds the quest an item starts to its tooltip.
---@return boolean isAdded It starts one
function StarterTooltip.addItemLines(tooltip, itemId)
    local questId = StarterTooltip.getItemQuestId(itemId)
    if not questId then
        return false
    end
    tooltip:AddLine(" ")
    addQuestLine(tooltip, questId, "offer")
    tooltip:Show() -- to fit the new line
    return true
end
