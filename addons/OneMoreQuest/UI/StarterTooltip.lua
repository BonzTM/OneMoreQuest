local _, ns = ...

-- Quests that start from a dropped item, on two tooltips: a creature's names the quests an item it drops would start
-- (only those the player can pick up now, as Questie does), and the item's own names the quest it starts (the game
-- says only "This Item Begins a Quest"). Each quest is one line: the game's "!", then its level and title in the
-- level's difficulty colour.
local StarterTooltip = {}
ns.StarterTooltip = StarterTooltip

local BANG_ATLAS = "QuestNormal"
local BANG_SIZE = 14

---@return string markup The game's quest "!" to put before a title, with a space after it; "" where the client has none
local function getBangMarkup()
    if CreateAtlasMarkup then
        return CreateAtlasMarkup(BANG_ATLAS, BANG_SIZE, BANG_SIZE) .. " "
    end
    return ""
end

---@return string title "[23] A Furbolg's Last Words", or the title alone when the database knows no level
---@return number level The quest's level, 0 when unknown
local function composeTitle(questId)
    local level = ns.Database.getQuestField(questId, "questLevel") or 0
    local name = ns.QuestText.getTitle(questId, ns.Database.getQuestField(questId, "name") or ("Quest " .. questId))
    if type(level) ~= "number" or level <= 0 then
        return name, 0
    end
    return string.format("[%d] %s", level, name), level
end

---Adds one quest's line: the "!", the title in its level's colour, and the experience at the right.
local function addQuestLine(tooltip, questId)
    local title, level = composeTitle(questId)
    local color = level > 0 and ns.Widgets.getDifficultyColor(level) or ns.Widgets.COLORS.gold
    ns.QuestTooltip.addTitle(tooltip, getBangMarkup() .. title, questId, color, true)
end

---@return number[] itemIds The items a quest starts from
local function getStartItemIds(questId)
    return (ns.Database.getQuestField(questId, "startedBy") or {})[3] or {}
end

---@return boolean isSeen One of the items a quest starts from has dropped for the player: from this creature, or
---from any when npcId is nil
local function hasSeenStartItem(questId, npcId)
    for _, itemId in ipairs(getStartItemIds(questId)) do
        if ns.Spoilers.hasSeenDrop(itemId, npcId) then
            return true
        end
    end
    return false
end

---@return boolean isTold Where a quest is picked up may be told (Spoilers' "pickup": always, once its starter was
---met, never). A quest from a drop counts as met once its item dropped, or once this creature was killed, as the
---map's "!" counts it.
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
    return choice ~= "met" or ns.Spoilers.hasSeenDrop(itemId) or ns.QuestState.getItemCount(itemId) ~= 0
end

---@return number[] questIds The quests an item a creature drops would start, that the player can pick up now
function StarterTooltip.composeCreature(npcId)
    local questIds = {}
    if not npcId then
        return questIds
    end
    local player = ns.Availability.getPlayer()
    for _, questId in ipairs(ns.Availability.getDropStartedQuestIds(npcId)) do
        if ns.Availability.isDropStartOpen(questId, player) and isDropStartTold(questId, npcId) then
            questIds[#questIds + 1] = questId
        end
    end
    return questIds
end

---Adds the quests a creature's drops start to its tooltip.
---@return boolean isAdded It starts one at least
function StarterTooltip.addCreatureLines(tooltip, npcId)
    local questIds = StarterTooltip.composeCreature(npcId)
    if #questIds == 0 then
        return false
    end
    tooltip:AddLine(" ")
    for _, questId in ipairs(questIds) do
        addQuestLine(tooltip, questId)
    end
    tooltip:Show() -- to fit the new lines
    return true
end

---@return number? questId The quest an item starts, unless the player has handed it in already or the spoiler
---choices hold it back
function StarterTooltip.getItemQuestId(itemId)
    local questId = ns.Database.getItemField(itemId, "startQuest")
    if type(questId) ~= "number" or questId <= 0 or ns.QuestState.isTurnedIn(questId) then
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
    addQuestLine(tooltip, questId)
    tooltip:Show() -- to fit the new line
    return true
end
