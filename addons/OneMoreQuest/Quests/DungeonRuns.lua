local _, ns = ...

-- A dungeon's quests as the runs they take: the trips inside. A quest needs a run of its own when an earlier quest of
-- its chain sends the player out of the dungeon to hand it in: Uldaman's necklace is found inside and handed in in
-- Orgrimmar, and only then comes the next step, back inside. For each run: what to see to before going in (the quests
-- to have and to pick up, the level, the group), what to do inside, and where to hand in after. Then the party on the
-- first run's quests, and what all the runs give together. The Dungeons tab draws it (Log/DungeonPage.lua).
local DungeonRuns = {}
ns.DungeonRuns = DungeonRuns

local GROUP_SIZE = 5 -- a dungeon's group; a raid's is not counted
local OBJECTIVE_TYPES = { { key = 1, kind = "monster" }, { key = 2, kind = "object" }, { key = 3, kind = "item" } }

---@class DungeonRunStep
---@field text string What to do, or who to see
---@field note string? Under it, quieter: where, from whom, why
---@field questId number? The quest it is about: a click opens it
---@field isDone boolean? A checklist item already seen to
---@field isShare boolean? A click shares questId with the party instead of opening it
---@field isFollowUp boolean? A hand-in step that is the next quest of a chain, taken on the way back

---@class DungeonTrip
---@field index number 1 for the run that can be made now
---@field checklist DungeonRunStep[] Before going in
---@field inside DungeonRunStep[] In the dungeon
---@field handIn DungeonRunStep[] After, outside
---@field questIds number[] The quests the run is for, for what they give
---@field afterTitle string? The quest whose hand-in opens this run
---@field readyCount number Checklist items already seen to
---@field lanes { chainKey: number, questIds: number[] }[] The run's chains, each its steps in order
---@field tree table[] The run's quests as a tree: { questId, title, level, state, path, children, afterTitle?,
---steps?, doneStepCount }, each under the quest it needs first; steps, its whole storyline (DungeonChainStep)
---@field isInsideById table<number, boolean> The run's quests done (taken, worked on or handed in) inside

local factsByKey, factsVersion = {}, nil -- how each quest stands to a dungeon, kept while the dungeons stay the same

local function contains(list, value)
    for _, listed in ipairs(list) do
        if listed == value then
            return true
        end
    end
    return false
end

-- What a quest's work asks, as the map's glyphs and the game's cursors say it, by the database's kind of objective: an
-- item to get first (it may drop from the creatures also named), then creatures to kill, then objects to use
local WORK_GLYPHS = {
    { index = 3, glyph = "loot", type = "item" },
    { index = 1, glyph = "kill", type = "monster" },
    {
        index = 2,
        glyph = "use",
        type = "object",
    },
}

---@return string? glyph What the quest's work is ("loot", "kill", "use"); nil for one that asks nothing
---@return string? objectiveType Its objective's kind, as Location.getObjectivePlaces takes it
local function getWorkGlyph(objectives)
    for _, work in ipairs(WORK_GLYPHS) do
        if next(objectives[work.index] or {}) ~= nil then
            return work.glyph, work.type
        end
    end
    return nil, nil
end

---@return string? zoneName The zone of the first of the places
local function getZoneNameOf(places)
    local place = places and places[1]
    local zoneId = place and (place.mapZoneId or place.groupZoneId or place.zoneId)
    return zoneId and ns.Database.getZoneName(zoneId) or nil
end

---@return string? zoneName Where a quest is taken: its giver's zone; for one started by an item, the dungeon it drops
---in (An Unholy Alliance's scroll, in Razorfen Kraul), else the zone of what drops it
local function getTakeZoneName(questId)
    local zoneName = getZoneNameOf(ns.Location.getStarterPlaces(questId))
    if zoneName then
        return zoneName
    end
    local dungeon = ns.Database.getDungeon(ns.Location.getPickupDungeonId(questId) or 0)
    if dungeon then
        return dungeon.name
    end
    local source = ns.Location.getStartItemSource(questId)
    return source and not source.isWorldDrop and getZoneNameOf(source.places) or nil
end

---@return table facts Where a quest's parts are, read from where its people and things stand: picked up, worked on
---or handed in inside the dungeon; what its work is, and the zone each part is in
local function readPlaceFacts(questId, dungeonId)
    local version = ns.Database.getDungeonsVersion()
    if version ~= factsVersion then
        factsByKey, factsVersion = {}, version
    end
    local key = questId .. ":" .. dungeonId
    local facts = factsByKey[key]
    if not facts then
        local objectives = ns.Database.getQuestField(questId, "objectives") or {}
        local workGlyph, objectiveType = getWorkGlyph(objectives)
        facts = {
            workGlyph = workGlyph,
            takeZoneName = getTakeZoneName(questId),
            workZoneName = objectiveType and getZoneNameOf(ns.Location.getObjectivePlaces(questId, objectiveType, 1)),
            handZoneName = getZoneNameOf(ns.Location.getFinisherPlaces(questId)),
            isPickedUpInside = ns.Location.getPickupDungeonId(questId) == dungeonId,
            isWorkedInside = contains(ns.Location.getObjectivesDungeonIds(questId), dungeonId),
            isHandedInInside = ns.Location.getFinisherDungeonId(questId) == dungeonId,
            hasObjectives = next(objectives[1] or {}) ~= nil or next(objectives[2] or {}) ~= nil or next(
                objectives[3] or {}
            ) ~= nil,
        }
        factsByKey[key] = facts
    end
    return facts
end

---How a quest stands to the dungeon. A quest of the dungeon's own list (the DungeonJournal addon's word, or the
---database's filing) does its work in there even where its creatures also stand outside (the Shadowforge dwarves of
---Uldaman's dig): its objectives are the dungeon's. Where it is picked up, Location.getPickupDungeonId says (for
---every part of the addon alike).
---@return { isPickedUpInside: boolean, isWorkedInside: boolean, isHandedInInside: boolean, isOutsideOnly: boolean, place: table } facts
local function readFacts(questId, context)
    local placeFacts = readPlaceFacts(questId, context.dungeonId)
    -- The journal's word, where it has one: outside, or inside (Egg Freezing's, in Upper Blackrock Spire, is outside
    -- Scholomance, whose storyline it is a step of)
    local journalWork = ns.Database.isQuestWorkedInside(questId)
    if journalWork then
        -- (inside, yes, but which dungeon the journal does not say: this one where the quest's work stands in it, or
        -- where nothing of its work is placed and the journal lists the quest for it)
        local hasPlaces = next(ns.Location.getObjectivesDungeonIds(questId) or {}) ~= nil
        journalWork = placeFacts.isWorkedInside
            or (not hasPlaces and ns.Location.getListedOrChainDungeonId(questId) == context.dungeonId)
    end
    local isDungeonWork = journalWork == nil and context.isDungeonQuest[questId] == true
    local facts = {
        isPickedUpInside = placeFacts.isPickedUpInside,
        isWorkedInside = journalWork
            or (journalWork == nil and (placeFacts.isWorkedInside or (isDungeonWork and placeFacts.hasObjectives))),
        isHandedInInside = placeFacts.isHandedInInside,
        isDungeonQuest = isDungeonWork, -- (one of its own whose work the journal does not put outside)
        place = placeFacts,
    }
    facts.isOutsideOnly = not (facts.isPickedUpInside or facts.isWorkedInside or facts.isHandedInInside)
    return facts
end

---@return boolean isLeaving The quest is one of the dungeon's, or taken or worked on inside, and handed in outside:
---the player has to come out before the next step of its chain
local function isLeaving(questId, context)
    local facts = readFacts(questId, context)
    local isInside = facts.isDungeonQuest or facts.isPickedUpInside or facts.isWorkedInside
    return isInside and not facts.isHandedInInside
end

---@return number tripIndex The run a quest behind a lead-in is done on: one more for each earlier step of its chain
---that has to be handed in outside
---@return number? openerId The last of those steps: its hand-in opens the run
local function getTripIndex(quest, context)
    local tripIndex, openerId = 1, nil
    local leadInIds, player = quest.leadInIds or {}, ns.Availability.getPlayer()
    for index, leadInId in ipairs(leadInIds) do
        -- (one the next step needs only taken, not handed in, is done on the same trip: The Essence of Aku'Mai,
        -- taken, opens Allegiance to the Old Gods)
        local blocker = ns.Availability.getBlocker(leadInIds[index + 1] or quest.questId, player)
        local isNeededHandedIn = not (blocker and blocker.questId == leadInId and blocker.isAfter == false)
        if isNeededHandedIn and isLeaving(leadInId, context) then
            tripIndex, openerId = tripIndex + 1, leadInId
        end
    end
    return tripIndex, openerId
end

local function formatTitle(quest)
    return string.format("[%d] %s", quest.level or 0, quest.title or ns.QuestText.getQuestName(quest.questId) or "")
end

local function getQuestName(questId)
    return ns.QuestText.getQuestName(questId) or ns.L("an earlier quest")
end

---@return string? name Who takes the quest in, and where (the zone)
local function getFinisher(questId)
    local places, finisherName = ns.Location.getFinisherPlaces(questId)
    local place = places and places[1]
    local zoneName = place and ns.Database.getZoneName(place.mapZoneId or place.groupZoneId or place.zoneId)
    return finisherName, zoneName
end

local function joinNote(...)
    local parts = {}
    for index = 1, select("#", ...) do
        local part = select(index, ...)
        if part and part ~= "" then
            parts[#parts + 1] = part
        end
    end
    return #parts > 0 and table.concat(parts, ns.Widgets.MIDDLE_DOT) or nil -- (Widgets loads after this file)
end

---@return DungeonTrip trip The run of that number, made when first asked for
local function getTrip(plan, tripIndex)
    for index = #plan.runs + 1, tripIndex do
        plan.runs[index] = {
            index = index,
            checklist = {},
            inside = {},
            handIn = {},
            questIds = {},
            followUpIds = {},
            isInsideById = {},
            lanes = {},
            nodes = {},
            readyCount = 0,
        }
    end
    return plan.runs[tripIndex]
end

local function addStep(list, step)
    list[#list + 1] = step
end

---@return number chainKey The first quest of the chain a quest is a step of (its first lead-in), or the quest itself:
---the steps of one chain share it, so a run shows them as one row
local function getChainKey(quest)
    return quest.leadInIds and quest.leadInIds[1] or quest.questId
end

---@return string[] parts What a quest in the log still asks for, as its objectives say it
local function readLogObjectives(quest)
    local parts = {}
    local logQuest = ns.QuestState.getQuest(quest.questId)
    for _, objective in ipairs(logQuest and logQuest.objectives or {}) do
        if not objective.isFinished then
            parts[#parts + 1] = objective.shownLabel or objective.label or ""
        end
    end
    return parts
end

---@return string[] parts What a quest not taken yet will ask for, as the database has it: the creatures, the objects,
---the items, each with where it comes from. With the Spoilers choice on, only that its work is in there.
local function readDatabaseObjectives(quest)
    if ns.Spoilers.isActive() then
        return { ns.L("Its work inside") }
    end
    local parts = {}
    local objectives = ns.Database.getQuestField(quest.questId, "objectives") or {}
    for _, objectiveType in ipairs(OBJECTIVE_TYPES) do
        for index, entry in ipairs(objectives[objectiveType.key] or {}) do
            local name = objectiveType.kind == "item" and ns.Database.getItemField(entry[1], "name")
                or objectiveType.kind == "monster" and ns.Database.getNpcField(entry[1], "name")
                or ns.Database.getObjectField(entry[1], "name")
            local _, sourceText = ns.Location.getObjectiveInfo(quest.questId, objectiveType.kind, index)
            if name then
                parts[#parts + 1] = sourceText and string.format("%s (%s)", name, sourceText) or name
            end
        end
    end
    return parts
end

---Before going in: a quest in the log is seen to; one to pick up outside is to do, saying who gives it (and, on a
---later run, which hand-in opens it).
local function addChecklistStep(trip, entry, facts)
    local quest = entry.quest
    local step = { title = formatTitle(quest), questId = quest.questId, chainKey = getChainKey(quest) }
    if entry.isInLog then
        step.text, step.isDone = step.title, true
        step.note = quest.isLeadIn and ns.L("Lead-in for %s", quest.leadsToTitle) or ns.L("In your log")
    elseif not (entry.isFoundInside or facts.isPickedUpInside) then
        local lastLeadInId = quest.leadInIds and quest.leadInIds[#quest.leadInIds]
        local opens = lastLeadInId and ns.L("once %s is handed in", getQuestName(lastLeadInId))
        step.text, step.isDone = ns.L("Pick up %s", step.title), false
        step.note = joinNote(quest.starterName, opens)
    else
        return
    end
    addStep(trip.checklist, step)
end

---Inside: one row for the quest: given in there, what it asks for (each thing with where it comes from), and its
---hand-in when that is in there too.
local function addInsideStep(trip, entry, facts)
    local quest = entry.quest
    local parts = {}
    if not entry.isInLog and (entry.isFoundInside or facts.isPickedUpInside) then
        local source = quest.startType == "item" and "Drops inside: %s" or "Given inside: %s"
        parts[1] = ns.L(source, quest.itemName or quest.starterName or ns.L("unknown"))
    end
    if facts.isWorkedInside then
        for _, part in ipairs(entry.isInLog and readLogObjectives(quest) or readDatabaseObjectives(quest)) do
            parts[#parts + 1] = part
        end
    end
    if facts.isHandedInInside then
        parts[#parts + 1] = ns.L("Hand it in to %s", (getFinisher(quest.questId)) or ns.L("unknown"))
    end
    if #parts > 0 then
        addStep(trip.inside, {
            text = formatTitle(quest),
            title = formatTitle(quest),
            note = table.concat(parts, ns.Widgets.MIDDLE_DOT),
            questId = quest.questId,
            chainKey = getChainKey(quest),
        })
    end
end

---After: who takes the quest in, and where.
local function addHandInStep(trip, entry, facts)
    if facts.isHandedInInside or (entry.quest.isLeadIn and facts.isOutsideOnly) then
        return
    end
    local finisherName, zoneName = getFinisher(entry.quest.questId)
    addStep(trip.handIn, {
        text = finisherName or ns.L("Unknown giver"),
        zoneName = zoneName,
        title = entry.quest.title,
        questId = entry.quest.questId,
        chainKey = getChainKey(entry.quest),
    })
end

---Puts a quest on its chain's lane in a run (the dungeon diagram draws a lane a row): the chain's steps in order.
local function addToLane(trip, chainKey, questId)
    local lane
    for _, existing in ipairs(trip.lanes) do
        lane = existing.chainKey == chainKey and existing or lane
    end
    if not lane then
        lane = { chainKey = chainKey, questIds = {} }
        trip.lanes[#trip.lanes + 1] = lane
    end
    lane.questIds[#lane.questIds + 1] = questId
end

---@return string? name What an item comes from, in a word or two: the creature that drops it, the object it is
---found in; "buy or make" for one sold or crafted
local function getSourceName(itemId)
    if ns.Drops.isGotOtherwise(itemId) then
        return ns.L("buy or make")
    end
    return (ns.Location.getItemSource(itemId))
end

---@return string[] parts What a quest asks for, short: its things and where they come from ("Cultist Ear, Twilight
---Grunt"); for a quest in the log, what it still asks for, as its objectives say it
local function readWork(entry)
    if entry.isInLog then
        return readLogObjectives(entry.quest)
    end
    if ns.Spoilers.isActive() then
        return { ns.L("Its work inside") }
    end
    local names, onlySource = {}, nil
    local objectives = ns.Database.getQuestField(entry.quest.questId, "objectives") or {}
    for _, objectiveType in ipairs(OBJECTIVE_TYPES) do
        for _, objective in ipairs(objectives[objectiveType.key] or {}) do
            local name = objectiveType.kind == "item" and ns.Database.getItemField(objective[1], "name")
                or objectiveType.kind == "monster" and ns.Database.getNpcField(objective[1], "name")
                or ns.Database.getObjectField(objective[1], "name")
            if name then
                names[#names + 1] = name
                onlySource = objectiveType.kind == "item" and getSourceName(objective[1]) or nil
            end
        end
    end
    -- One thing: what it comes from too ("Eye of Mugg, Overlord Mugg"); several: their names alone
    if #names == 1 and onlySource then
        names[1] = names[1] .. ", " .. onlySource
    end
    return names
end

---@return { text: string, isInside: boolean, kind: string }[] path Where a quest's steps happen, in order: who gives
---it ("giver", left out for one in the log: it is had), what it asks for ("work"), who takes it in ("finisher"); each
---inside the dungeon or out of it
local function composePath(entry, facts)
    local quest, path = entry.quest, {}
    if not entry.isInLog then
        local giver = quest.startType == "item" and quest.itemName or quest.starterName
        if giver then
            path[#path + 1] =
                { text = giver, isInside = facts.isPickedUpInside or entry.isFoundInside == true, kind = "giver" }
        end
    end
    local work = readWork(entry)
    if #work > 0 then
        local shown = #work > 2 and { work[1], work[2], ns.L("and %d more", #work - 2) } or work
        path[#path + 1] = { text = table.concat(shown, ", "), isInside = facts.isWorkedInside, kind = "work" }
    end
    local finisherName = getFinisher(quest.questId)
    if finisherName then
        path[#path + 1] = { text = finisherName, isInside = facts.isHandedInInside, kind = "finisher" }
    end
    return path
end

---@return string state Where the character stands with a quest of the tree, for its mark: "ready" (in the log, done),
---"log", "open" (to pick up now) or "later" (after the quest above it)
local function getNodeState(entry)
    if entry.isInLog then
        local logQuest = ns.QuestState.getQuest(entry.quest.questId)
        return logQuest and logQuest.isComplete and "ready" or "log"
    end
    return entry.isBehind and "later" or "open"
end

---@return string? name Who gives a quest: the first of its givers who will talk to the character, else the thing
---that starts it
local function getGiverName(questId)
    local startedBy = ns.Database.getQuestField(questId, "startedBy") or {}
    for _, npcId in ipairs(startedBy[1] or {}) do
        if ns.Database.isNpcFriendly(npcId) then
            return ns.Database.getNpcField(npcId, "name")
        end
    end
    local objectId, itemId = (startedBy[2] or {})[1], (startedBy[3] or {})[1]
    return objectId and ns.Database.getObjectField(objectId, "name")
        or itemId and ns.Database.getItemField(itemId, "name")
end

---@return string state Where the character stands with an earlier step of a chain: "done", "ready", "log", "open"
---(can be picked up now) or "later"
local function getChainStepState(questId)
    if ns.QuestState.isTurnedIn(questId) then
        return "done"
    elseif ns.QuestState.isInLog(questId) then
        local logQuest = ns.QuestState.getQuest(questId)
        return logQuest and logQuest.isComplete and "ready" or "log"
    end
    return ns.Availability.getBlocker(questId, ns.Availability.getPlayer()) and "later" or "open"
end

---@class DungeonRouteStop
---@field kind string "take", "work" or "hand"
---@field glyph string? The work's kind: "loot", "kill" or "use"
---@field isInside boolean
---@field zoneName string? The zone it is in, outside; nil where not known

---A quest's way in stops: where it is taken (none once it is), its work (none for one that asks nothing) and where it
---is handed in, each inside the dungeon or in its zone outside.
---@param facts table As readFacts gives them
---@return DungeonRouteStop[] route
local function composeRoute(facts, isTaken)
    local place, route = facts.place, {}
    if not isTaken then
        route[#route + 1] = { kind = "take", isInside = facts.isPickedUpInside, zoneName = place.takeZoneName }
    end
    if place.workGlyph then
        route[#route + 1] =
            { kind = "work", glyph = place.workGlyph, isInside = facts.isWorkedInside, zoneName = place.workZoneName }
    elseif facts.isDungeonQuest then
        -- (one of the dungeon's own that the database gives no objective, as an event to see or a name to learn: its
        -- work is in there all the same, The Spider God's)
        route[#route + 1] = { kind = "work", glyph = "use", isInside = true }
    end
    route[#route + 1] = { kind = "hand", isInside = facts.isHandedInInside, zoneName = place.handZoneName }
    return route
end

---@class DungeonChainStep
---@field questId number
---@field number number Its place in the storyline, 1 for the first
---@field title string
---@field level number
---@field state string "done", "ready", "log", "open", "later"; the quest itself, its node's state
---@field giverName string?
---@field neededBy number? The quest it was needed for: steps needed by the same one are done side by side
---@field isSelf boolean? The quest the steps lead to
---@field route DungeonRouteStop[]? Where it is taken, done and handed in; none for a step done

---A quest's storyline as DungeonJournal lists it: every quest before it, numbered, earliest first, then the quest.
---@return DungeonChainStep[]? steps nil for a quest no other comes before
---@return number doneCount The steps before it already handed in
local function composeChainSteps(questId, nodeState, context)
    local questIds, neededBy = ns.Chain.getStepsBefore(questId)
    if #questIds == 0 then
        return nil, 0
    end
    local steps, doneCount = {}, 0
    for index, stepQuestId in ipairs(questIds) do
        local state = getChainStepState(stepQuestId)
        doneCount = doneCount + (state == "done" and 1 or 0)
        steps[index] = {
            questId = stepQuestId,
            number = index,
            title = getQuestName(stepQuestId),
            level = ns.Database.getQuestField(stepQuestId, "questLevel") or 0,
            state = state,
            giverName = getGiverName(stepQuestId),
            neededBy = neededBy[stepQuestId],
            route = state ~= "done"
                    and composeRoute(readFacts(stepQuestId, context), state == "log" or state == "ready")
                or nil,
        }
    end
    steps[#steps + 1] = {
        questId = questId,
        number = #steps + 1,
        title = getQuestName(questId),
        level = ns.Database.getQuestField(questId, "questLevel") or 0,
        state = nodeState,
        giverName = getGiverName(questId),
        isSelf = true,
        route = composeRoute(readFacts(questId, context), nodeState == "log" or nodeState == "ready"),
    }
    return steps, doneCount
end

---Adds a quest to its run's tree; Each quest hangs under the one it needs first (its last lead-in), when that one
---is in the run too (DungeonRuns.compose joins them once every quest is in).
local function addNode(trip, entry, facts, context)
    local quest = entry.quest
    local state = getNodeState(entry)
    local steps, doneStepCount = composeChainSteps(quest.questId, state, context)
    trip.nodes[#trip.nodes + 1] = {
        steps = steps,
        doneStepCount = doneStepCount,
        questId = quest.questId,
        title = quest.title or getQuestName(quest.questId),
        level = quest.level or 0,
        state = state,
        path = composePath(entry, facts),
        route = composeRoute(facts, entry.isInLog),
        -- Who gives a quest not taken yet, and where: what a guide to the dungeon says first
        giver = not entry.isInLog and (quest.starterName or quest.itemName) and {
            name = quest.startType == "item" and quest.itemName or quest.starterName,
            place = quest.nearestPlace or (quest.places or {})[1],
            isInside = facts.isPickedUpInside or entry.isFoundInside == true,
            isItem = quest.startType == "item",
        } or nil,
        parentId = quest.leadInIds and quest.leadInIds[#quest.leadInIds] or nil,
        -- A lead-in picked up outside, before the dungeon's own quest it opens: what that is (Venom Bottles, in the
        -- Hinterlands, for Zul'Farrak's The Spider God)
        leadsToTitle = quest.isLeadIn and quest.leadsToTitle or nil,
        isOptional = ns.Database.isQuestOptional(quest.questId), -- (the journal's word: not needed for what follows)
        children = {},
    }
end

---Joins a run's quests into its tree: each under the quest it needs first; one whose earlier quest is in another
---run (or none) at the top, saying which it comes after.
---A chain's next steps of the same name (the Platinum Discs, three times) are the one quest's row: it counts them,
---and their own follow-ups hang under it.
local function mergeSameNameSteps(node)
    while #node.children == 1 and node.children[1].title == node.title do
        local child = node.children[1]
        node.stepCount = (node.stepCount or 1) + 1
        node.children = child.children
    end
    for _, child in ipairs(node.children) do
        mergeSameNameSteps(child)
    end
end

local function growTree(trip)
    local byId = {}
    for _, node in ipairs(trip.nodes) do
        byId[node.questId] = node
    end
    trip.tree = {}
    for _, node in ipairs(trip.nodes) do
        local parent = node.parentId and byId[node.parentId]
        if parent and parent ~= node then
            parent.children[#parent.children + 1] = node
        else
            node.afterTitle = node.parentId and getQuestName(node.parentId) or nil
            trip.tree[#trip.tree + 1] = node
        end
    end
    for _, node in ipairs(trip.tree) do
        mergeSameNameSteps(node)
    end
end

---Puts one quest of the dungeon on its run. A step between two runs that is done all outside (the journal's
---translation in Kargath) goes with the hand-ins of the run before, as what to do on the way back; the run's tree
---and lanes leave it out: a chain that goes on outside and never comes back in is not the dungeon's any more, and
---one that does comes back on a later run, which shows it.
local function placeQuest(plan, entry, context)
    local quest = entry.quest
    local facts = readFacts(quest.questId, context)
    if facts.isOutsideOnly and entry.tripIndex > 1 and not entry.isInLog then
        local previous = getTrip(plan, entry.tripIndex - 1)
        previous.followUpIds[#previous.followUpIds + 1] = quest.questId
        addStep(previous.handIn, {
            text = quest.starterName or ns.L("Unknown giver"),
            title = formatTitle(quest),
            questId = quest.questId,
            chainKey = getChainKey(quest),
            isFollowUp = true,
        })
        return
    end
    local trip = getTrip(plan, entry.tripIndex)
    if entry.openerId and not trip.afterTitle then
        trip.afterTitle = getQuestName(entry.openerId)
    end
    trip.questIds[#trip.questIds + 1] = quest.questId
    trip.isInsideById[quest.questId] = not facts.isOutsideOnly
    addToLane(trip, getChainKey(quest), quest.questId)
    addNode(trip, entry, facts, context)
    addChecklistStep(trip, entry, facts)
    addInsideStep(trip, entry, facts)
    addHandInStep(trip, entry, facts)
end

---The checklist's steps of one chain as one row: "[39] Badlands Reagent Run > [42] Uldaman Reagent Run", ticked when
---every step is seen to, opening the first that is not.
local function mergeChecklistChain(steps)
    local first = steps[1]
    local merged = { chainKey = first.chainKey, isDone = true, questId = first.questId }
    local titles = {}
    for _, step in ipairs(steps) do
        titles[#titles + 1] = step.title
        merged.isDone = merged.isDone and step.isDone
    end
    local text = table.concat(titles, " > ")
    merged.text = first.isDone and text or ns.L("Pick up %s", text)
    merged.note = joinNote(first.note, ns.L("hand it in, then pick up the next"))
    return merged
end

---Inside, the steps of one chain as one row: the first quest's title, each step's work after the other.
local function mergeInsideChain(steps)
    local merged = { text = steps[1].text, questId = steps[1].questId, chainKey = steps[1].chainKey }
    local notes = { steps[1].note }
    for index = 2, #steps do
        local step = steps[index]
        if steps[1].note:find(step.note, 1, true) then
            notes[#notes + 1] = ns.L("then the next step there") -- (given where the step before was handed in)
        else
            local name = step.title == steps[1].title and ns.L("the next step") or step.title
            notes[#notes + 1] = ns.L("then %s", name) .. ": " .. step.note
        end
    end
    merged.note = table.concat(notes, "; ")
    return merged
end

---@return table[] groups The steps of a list by a key, in the order the keys first come
local function groupBy(steps, getKey)
    local groups, byKey = {}, {}
    for _, step in ipairs(steps) do
        local key = getKey(step)
        if not byKey[key] then
            byKey[key] = {}
            groups[#groups + 1] = byKey[key]
        end
        table.insert(byKey[key], step)
    end
    return groups
end

local function getStepChainKey(step)
    return step.chainKey or step.text
end

---The hand-ins by who takes them: one row each, the quests in its note, and the chain's next step taken there
---("then [42] Translating the Journal").
local function mergeHandIns(steps)
    local rows = {}
    for _, group in
        ipairs(groupBy(steps, function(step)
            return step.isFollowUp and ("chain:" .. tostring(step.chainKey))
                or (step.text .. "|" .. (step.zoneName or ""))
        end))
    do
        local first = group[1]
        local titles = {}
        for _, step in ipairs(group) do
            titles[#titles + 1] = step.isFollowUp and ns.L("then %s", step.title) or step.title
        end
        rows[#rows + 1] = {
            text = first.isFollowUp and ns.L("Then %s", first.title) or first.text,
            note = first.isFollowUp and first.text or joinNote(first.zoneName, table.concat(titles, ", ")),
            title = first.title,
            questId = first.questId,
            chainKey = first.chainKey,
            isFollowUp = first.isFollowUp,
        }
    end
    -- A chain's next step goes with the hand-in it follows, when that is someone's here
    local merged, byChain = {}, {}
    for _, row in ipairs(rows) do
        local target = row.isFollowUp and byChain[row.chainKey]
        if target then
            target.note = joinNote(target.note, ns.L("then %s", row.title))
        else
            merged[#merged + 1] = row
            byChain[row.chainKey] = byChain[row.chainKey] or row
        end
    end
    return merged
end

---Each run's lists with a chain's steps (and a giver's hand-ins) together: a row each, not a line per thing.
local function mergeSteps(trip)
    local checklist, inside = {}, {}
    for _, group in ipairs(groupBy(trip.checklist, getStepChainKey)) do
        checklist[#checklist + 1] = #group > 1 and mergeChecklistChain(group) or group[1]
    end
    for _, group in ipairs(groupBy(trip.inside, getStepChainKey)) do
        inside[#inside + 1] = #group > 1 and mergeInsideChain(group) or group[1]
    end
    trip.checklist, trip.inside, trip.handIn = checklist, inside, mergeHandIns(trip.handIn)
end

---@return table[] entries The dungeon's quests still to do, each with the run it is done on, the earliest runs first
local function collectEntries(run, context)
    local entries = {}
    for _, quest in ipairs(run.inLog) do
        entries[#entries + 1] = { quest = quest, isInLog = true, tripIndex = 1 }
    end
    for _, quest in ipairs(run.pickUp) do
        entries[#entries + 1] = { quest = quest, tripIndex = 1 }
    end
    for _, quest in ipairs(run.foundInside) do
        entries[#entries + 1] = { quest = quest, isFoundInside = true, tripIndex = 1 }
    end
    for _, quest in ipairs(run.behindLeadIn) do
        local tripIndex, openerId = getTripIndex(quest, context)
        entries[#entries + 1] = { quest = quest, tripIndex = tripIndex, openerId = openerId, isBehind = true }
    end
    -- By run; in a run, the quests in the log first (the checklist's ticks on top), then by level
    table.sort(entries, function(first, second)
        if first.tripIndex ~= second.tripIndex then
            return first.tripIndex < second.tripIndex
        end
        if (first.isInLog == true) ~= (second.isInLog == true) then
            return first.isInLog == true
        end
        if (first.quest.level or 0) ~= (second.quest.level or 0) then
            return (first.quest.level or 0) < (second.quest.level or 0)
        end
        return first.quest.questId < second.quest.questId
    end)
    return entries
end

---@return { size: number, lacking: { title: string, names: string[] }? } group How many are in the group, and the
---first quest of the run in the player's log that a member can still be given
local function readGroup(questIds)
    local units = ns.Party.getUnits()
    local group = { size = #units + 1 }
    for _, questId in ipairs(questIds) do
        if ns.QuestState.isInLog(questId) then
            local names = {}
            for _, member in ipairs(ns.Party.getMembers(questId)) do
                if member.status.state == "can" or member.status.state == "unknown" then
                    names[#names + 1] = member.name
                end
            end
            if #names > 0 then
                group.lacking = { title = getQuestName(questId), names = names, questId = questId }
                return group
            end
        end
    end
    return group
end

---The first run's own checks: the player's level against the dungeon's, and the group (a dungeon's: five).
local function addFirstRunChecks(trip, levels, isRaid)
    local level = UnitLevel and UnitLevel("player") or 0
    if levels.minLevel and level > 0 then
        addStep(trip.checklist, {
            text = ns.L("Level %d", level),
            note = level >= levels.minLevel
                    and ns.L("The dungeon is for levels %d-%d", levels.minLevel, levels.maxLevel or levels.minLevel)
                or ns.Lp(levels.minLevel - level, "%d level short", "%d levels short"),
            isDone = level >= levels.minLevel,
        })
    end
    if isRaid then
        return
    end
    local group = readGroup(trip.questIds)
    local lacking = group.lacking
    addStep(trip.checklist, {
        text = ns.L("A group: %d of %d", group.size, GROUP_SIZE),
        note = lacking and ns.L("Share %s with %s", lacking.title, table.concat(lacking.names, ", ")) or nil,
        questId = lacking and lacking.questId or nil,
        isShare = lacking ~= nil,
        isDone = group.size >= GROUP_SIZE and not lacking,
    })
end

---Takes out a run with none of the dungeon's quests in it (its number was reached only by a chain whose steps there
---are all done outside): what was to be done on the way back from it goes with the run before; the runs left are
---numbered in order.
local function dropEmptyRuns(plan)
    local kept = {}
    for _, trip in ipairs(plan.runs) do
        local previous = kept[#kept]
        if #trip.questIds > 0 or not previous then
            kept[#kept + 1] = trip
        else
            for _, step in ipairs(trip.handIn) do
                previous.handIn[#previous.handIn + 1] = step
            end
            for _, questId in ipairs(trip.followUpIds) do
                previous.followUpIds[#previous.followUpIds + 1] = questId
            end
        end
    end
    for index, trip in ipairs(kept) do
        trip.index = index
    end
    plan.runs = kept
end

---Splits a dungeon's quests into runs.
---@param run DungeonRun What the character has to do there (Availability.getDungeonRun)
---@param options { dungeonId: number, minLevel: number?, maxLevel: number?, isRaid: boolean? }
---@return { runs: DungeonTrip[] } plan No runs when nothing is left to do there
function DungeonRuns.compose(run, options)
    local plan = { runs = {} }
    local context = { dungeonId = options.dungeonId, isDungeonQuest = {} }
    for _, questId in ipairs(ns.Availability.getZoneQuestIds(options.dungeonId)) do
        context.isDungeonQuest[questId] = true
    end
    for _, entry in ipairs(collectEntries(run, context)) do
        placeQuest(plan, entry, context)
    end
    dropEmptyRuns(plan)
    if plan.runs[1] then
        addFirstRunChecks(plan.runs[1], { minLevel = options.minLevel, maxLevel = options.maxLevel }, options.isRaid)
    end
    for _, trip in ipairs(plan.runs) do
        growTree(trip)
        mergeSteps(trip)
        for _, step in ipairs(trip.checklist) do
            trip.readyCount = trip.readyCount + (step.isDone and 1 or 0)
        end
    end
    return plan
end

---@return number[]? color A class's colour, as the game writes its names
local function getClassColor(classFile)
    local color = classFile and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]
    return color and { color.r, color.g, color.b } or nil
end

---@return string? zoneName Where a member is now, as their map names it
local function getUnitZone(unit)
    local mapId = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit(unit)
    local info = mapId and C_Map.GetMapInfo(mapId)
    return info and info.name or nil
end

---@return table[] members Each member of the party, as the page lists them: name, class colour, level, class, zone
local function readMembers(units)
    local members, byName = {}, {}
    for _, unit in ipairs(units) do
        local name = UnitName(unit)
        if type(name) == "string" then
            local className, classFile = UnitClass(unit)
            local member = {
                unit = unit,
                name = name,
                color = getClassColor(classFile),
                level = UnitLevel(unit),
                className = className,
                zoneName = getUnitZone(unit),
                questCount = 0,
            }
            members[#members + 1] = member
            byName[name] = member
        end
    end
    return members, byName
end

---@return table states Who of the party has a quest, can take it, did it, or cannot: their names by state
local function readQuestStates(questId, byName)
    local states = { has = {}, can = {}, done = {}, cannot = {}, unknown = {} }
    for _, member in ipairs(ns.Party.getMembers(questId)) do
        local state = member.status.state
        table.insert(states[state] or states.unknown, member.name)
        if state == "has" and byName[member.name] then
            byName[member.name].questCount = byName[member.name].questCount + 1
        end
    end
    return states
end

---@return table[] own Quests of the dungeon a member is on that the player does not have: theirs to bring along
local function readOwnQuests(dungeonId, members, shownIds)
    local own = {}
    if not (C_QuestLog and C_QuestLog.IsUnitOnQuest) then
        return own
    end
    for _, questId in ipairs(ns.Availability.getZoneQuestIds(dungeonId)) do
        if not shownIds[questId] and not ns.QuestState.isInLog(questId) then
            for _, member in ipairs(members) do
                if C_QuestLog.IsUnitOnQuest(member.unit, questId) then
                    own[#own + 1] = { member = member, questId = questId, title = getQuestName(questId) }
                end
            end
        end
    end
    return own
end

---The party on a run: each member, who has each of its quests and who could, and their own quests for the dungeon.
---@return table? party nil out of a party (in a raid too: its many members would not fit)
function DungeonRuns.composeParty(dungeonId, questIds)
    local units = ns.Party.getUnits()
    if #units == 0 or (IsInRaid and IsInRaid()) then
        return nil
    end
    local members, byName = readMembers(units)
    local quests, shownIds = {}, {}
    for _, questId in ipairs(questIds) do
        shownIds[questId] = true
        quests[#quests + 1] = {
            questId = questId,
            title = getQuestName(questId),
            states = readQuestStates(questId, byName),
            isMine = ns.QuestState.isInLog(questId),
        }
    end
    return {
        size = #units + 1,
        members = members,
        quests = quests,
        own = readOwnQuests(dungeonId, members, shownIds),
    }
end

---Adds what a quest gives as reputation to a sum by faction, in the order the factions come.
local function addReputation(rewards, questId)
    for _, entry in ipairs(ns.Database.getQuestField(questId, "reputationReward") or {}) do
        local factionId, amount = entry[1], entry[2]
        if type(factionId) == "number" and type(amount) == "number" and amount > 0 then
            if not rewards.reputation[factionId] then
                rewards.factionOrder[#rewards.factionOrder + 1] = factionId
            end
            rewards.reputation[factionId] = (rewards.reputation[factionId] or 0) + amount
        end
    end
end

---Adds a quest's items as a group of their own, with the quest they come from: the items it gives, and the ones to
---choose one of (a group each, so the page can say which).
local function addItems(rewards, questRewards, questId)
    local title = getQuestName(questId)
    if #(questRewards.items or {}) > 0 then
        rewards.groups[#rewards.groups + 1] = { questId = questId, title = title, items = questRewards.items }
    end
    if #(questRewards.choices or {}) > 0 then
        rewards.groups[#rewards.groups + 1] =
            { questId = questId, title = title, items = questRewards.choices, isChoice = true }
    end
end

---What every run left gives together: experience (each run's too), money, items and reputation.
---@param plan { runs: DungeonTrip[] }
---@return { experience: number, experienceByRun: number[], money: number, groups: { questId: number, title: string, items: table[], isChoice: boolean? }[], reputation: table<number, number>, factionOrder: number[], isLoading: boolean } rewards
function DungeonRuns.composeRewards(plan)
    local rewards = {
        experience = 0,
        experienceByRun = {},
        money = 0,
        groups = {},
        reputation = {},
        factionOrder = {},
        isLoading = false,
    }
    for index, trip in ipairs(plan.runs) do
        local runExperience = 0
        for _, questId in ipairs(trip.questIds) do
            local questRewards = ns.QuestState.getRewards(questId)
            rewards.isLoading = rewards.isLoading or questRewards.isLoading == true
            runExperience = runExperience + (questRewards.experience or 0)
            rewards.money = rewards.money + (questRewards.money or 0)
            addItems(rewards, questRewards, questId)
            addReputation(rewards, questId)
        end
        rewards.experienceByRun[index] = runExperience
        rewards.experience = rewards.experience + runExperience
    end
    return rewards
end

---The dungeon's quests handed in already, lowest level first, each with who gives it.
---@param done table[] The run's done quests (Availability.getDungeonRun's run.done: questId, title, level)
---@return { quests: table[] } done
function DungeonRuns.composeDone(done)
    local quests = {}
    for _, quest in ipairs(done) do
        quests[#quests + 1] = {
            questId = quest.questId,
            title = quest.title,
            level = quest.level,
            giverName = getGiverName(quest.questId),
        }
    end
    table.sort(quests, function(first, second)
        if first.level ~= second.level then
            return first.level < second.level
        end
        return first.title < second.title
    end)
    return { quests = quests }
end
