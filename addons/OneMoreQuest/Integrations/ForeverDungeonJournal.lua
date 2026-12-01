local _, ns = ...

-- DungeonJournal (folder ForeverDungeonJournal): a journal of every dungeon in WoW: Forever with its quests and the
-- way in, including the dungeons Forever added that QuestieDB does not know (the Drowned City, Blackmaw Hold...). It is
-- a quest data provider (the "questData" kind, Database.lua), asked after QuestieDB: for a quest QuestieDB files nowhere, the
-- journal's dungeon is where it belongs (Ancient Gurubashi Idol, the Drowned City), with its level and objective as
-- the journal has them. Which quests are a dungeon's is the journal's word (Database.getListedDungeonId): its lists
-- are kept by hand for Forever, where QuestieDB's filing and the places of a quest's work only guess. Only its data
-- is read (the global table it shares, ForeverDungeonJournal_NS: DB and INSTANCE_ID_TO_DUNGEON); nothing of the
-- journal's is called or changed.

---@return table? journal The journal's dungeons by name, when the addon has loaded them
local function getJournal()
    local namespace = rawget(_G, "ForeverDungeonJournal_NS")
    local journal = type(namespace) == "table" and namespace.DB
    return type(journal) == "table" and journal or nil
end

local function isAvailable()
    return ns.isAddOnLoaded("ForeverDungeonJournal") and getJournal() ~= nil
end

---@return boolean isDungeon A page of the journal for a dungeon, with its way in; not a quest chain's page (Tier 0.5,
---Onyxia Attunement), which lists quests done all over
local function isDungeonPage(key, entry)
    return type(key) == "string" and type(entry) == "table" and type(entry.entrance) == "table"
end

---@return table<string, boolean> names QuestieDB's dungeons' names; table<number, string> nameByAreaId each one's
---name by its area IDs (its wings' too)
local function readQuestieNames()
    local names, nameByAreaId = {}, {}
    for _, dungeon in ipairs(ns.Database.getQuestieDungeons()) do
        names[dungeon.name] = true
        nameByAreaId[dungeon.areaId] = dungeon.name
        for _, otherAreaId in ipairs(type(dungeon.otherAreaIds) == "table" and dungeon.otherAreaIds or {}) do
            nameByAreaId[otherAreaId] = nameByAreaId[otherAreaId] or dungeon.name
        end
    end
    return names, nameByAreaId
end

---@return string? name The QuestieDB dungeon a wing's page belongs to: its name opens the page's ("Scarlet Monastery:
---Armory", "Dire Maul: East") or ends it ("Lower Blackrock Spire"); the longest such name
local function findWingDungeonName(key, names)
    local found
    for name in pairs(names) do
        local isWing = key:sub(1, #name + 1) == name .. ":" or key:sub(-(#name + 1)) == " " .. name
        if isWing and (not found or #name > #found) then
            found = name
        end
    end
    return found
end

---@return table<string, string> nameByKey QuestieDB's name for each dungeon page's dungeon: by the game's number for
---the instance (the journal and QuestieDB both know it), else the same name, else the dungeon a wing belongs to. A
---page none matches is a dungeon of Forever's own (the Drowned City), under the journal's name.
local function matchQuestieNames()
    local namespace = rawget(_G, "ForeverDungeonJournal_NS")
    local names, nameByAreaId = readQuestieNames()
    local nameByKey = {}
    local keyByInstance = type(namespace.INSTANCE_ID_TO_DUNGEON) == "table" and namespace.INSTANCE_ID_TO_DUNGEON or {}
    for instanceId, key in pairs(keyByInstance) do
        local areaId = type(key) == "string" and ns.Database.getQuestieInstanceAreaId(instanceId)
        nameByKey[key] = areaId and nameByAreaId[areaId] or nil
    end
    for key, entry in pairs(getJournal() or {}) do
        if isDungeonPage(key, entry) and not nameByKey[key] then
            nameByKey[key] = names[key] and key or findWingDungeonName(key, names) or key
        end
    end
    return nameByKey
end

local dungeonNameByKey -- the journal's dungeon pages, by the name of the dungeon each is; built on first use
---@return string? name The dungeon a page of the journal is (OneMoreQuest's name for it); nil for a page of no dungeon
local function getDungeonName(key)
    if not dungeonNameByKey then
        if not ns.Database.isAvailable() then
            return nil -- matched once QuestieDB's dungeons are there
        end
        dungeonNameByKey = matchQuestieNames()
    end
    return dungeonNameByKey[key]
end

---@return table entries One of the journal's own tables (QUEST_PREREQ_CHAINS...), or an empty one where it has none
local function getNamespaceTable(name)
    local namespace = rawget(_G, "ForeverDungeonJournal_NS")
    local entries = type(namespace) == "table" and namespace[name]
    return type(entries) == "table" and entries or {}
end

-- questId -> { quest = the journal's entry, dungeonName = string? }, built on first use. Every page's quests, a
-- dungeon page's first: a quest also on a chain's page (Tier 0.5) is its dungeon's
local questsById
local function getQuests()
    if questsById then
        return questsById
    end
    if not ns.Database.isAvailable() then
        return {}
    end
    questsById = {}
    for key, entry in pairs(getJournal() or {}) do
        local quests = type(key) == "string"
            and type(entry) == "table"
            and type(entry.quests) == "table"
            and entry.quests
        local dungeonName = isDungeonPage(key, entry) and getDungeonName(key) or nil
        for _, quest in ipairs(quests or {}) do
            local questId = type(quest) == "table" and quest.id
            local known = type(questId) == "number" and questsById[questId]
            if type(questId) == "number" and not (known and known.dungeonName) then
                questsById[questId] = { quest = quest, dungeonName = dungeonName }
            end
        end
    end
    return questsById
end

---@return number? mask Every class the journal names for a class's quest ("PALADIN", or a list of them), as a quest's
---requiredClasses holds them; nil for a quest of any class
local function readClassMask(classOnly)
    local names = type(classOnly) == "table" and classOnly or { classOnly }
    local mask = 0
    for _, name in ipairs(names) do
        local classMask = type(name) == "string" and ns.Database.getClassMask(name)
        mask = mask + (classMask or 0)
    end
    return mask > 0 and mask or nil
end

-- The quest fields the journal has, as QuestieDB names them
local FIELDS = {
    -- Its side: "Both" any race (0), else the faction's races. The journal is the word on it (Important Heirlooms, for
    -- both sides, though QuestieDB has it the Alliance's alone)
    requiredRaces = function(listed)
        local faction = listed.quest.faction
        if faction == "Both" then
            return 0
        end
        return (faction == "Alliance" or faction == "Horde") and ns.Database.getFactionRaceMask(faction) or nil
    end,
    requiredClasses = function(listed)
        return listed.quest.classOnly and readClassMask(listed.quest.classOnly) or nil
    end,
    zoneOrSort = function(listed)
        local dungeon = ns.Database.getDungeonByName(listed.dungeonName)
        return dungeon and dungeon.areaId or nil
    end,
    questLevel = function(listed)
        return tonumber(listed.quest.level)
    end,
    requiredLevel = function(listed)
        return tonumber(listed.quest.requires)
    end,
    objectivesText = function(listed)
        return type(listed.quest.objective) == "string" and listed.quest.objective ~= "" and { listed.quest.objective }
            or nil
    end,
}

local npcsById -- npcId -> { name, spawns }, built on first use
---Who gives and takes the journal's quests, and where they stand: its quests' start and turn-in spots, each named,
---given to the creature QuestieDB says starts or ends that quest. QuestieDB is asked first, so only creatures it
---lacks (Forever's own) are filled in this way.
local function getNpcs()
    if npcsById then
        return npcsById
    end
    npcsById = {}
    local function add(spot, npcIds)
        local npcId = type(npcIds) == "table" and type(npcIds[1]) == "table" and npcIds[1][1]
        local zoneId = type(spot) == "table" and type(spot.mapID) == "number" and ns.Database.getAreaId(spot.mapID)
        if type(npcId) ~= "number" or not zoneId or type(spot.x) ~= "number" or type(spot.y) ~= "number" then
            return
        end
        local npc = npcsById[npcId]
        if not npc then
            npc = { name = type(spot.targetName) == "string" and spot.targetName or nil, spawns = {} }
            npcsById[npcId] = npc
        end
        local points = npc.spawns[zoneId] or {}
        npc.spawns[zoneId] = points
        local x, y = math.floor(spot.x * 1000 + 0.5) / 10, math.floor(spot.y * 1000 + 0.5) / 10
        for _, point in ipairs(points) do
            if point[1] == x and point[2] == y then
                return
            end
        end
        points[#points + 1] = { x, y }
    end
    for questId, listed in pairs(getQuests()) do
        add(listed.quest.startMap, ns.Database.getQuestField(questId, "startedBy"))
        add(listed.quest.turninMap, ns.Database.getQuestField(questId, "finishedBy"))
    end
    return npcsById
end

local chainsByQuestId -- [quest] = the storyline it is a step of (the journal's QUEST_PREREQ_CHAINS), built on first use

---@return table<number, number[]> chains Each storyline the journal lists, under each of its quests: its steps earliest
---first, the quest it leads to last (a quest's own, else the longest one it is a step of)
local function getChains()
    if chainsByQuestId then
        return chainsByQuestId
    end
    chainsByQuestId = {}
    for finalQuestId, steps in pairs(getNamespaceTable("QUEST_PREREQ_CHAINS")) do
        if type(finalQuestId) == "number" and type(steps) == "table" then
            local chain = {}
            for _, step in ipairs(steps) do
                local stepId = type(step) == "table" and step.id
                if type(stepId) == "number" and stepId > 0 and stepId ~= finalQuestId then
                    chain[#chain + 1] = stepId
                end
            end
            chain[#chain + 1] = finalQuestId
            for _, chainQuestId in ipairs(chain) do
                local known = chainsByQuestId[chainQuestId]
                local isOwn = chainQuestId == finalQuestId -- (a quest's own storyline is its own, however long another)
                local isKnownOwn = known and known[#known] == chainQuestId
                if #chain > 1 and (isOwn or (not isKnownOwn and (not known or #known < #chain))) then
                    chainsByQuestId[chainQuestId] = chain
                end
            end
        end
    end
    return chainsByQuestId
end

local questDataProvider = {
    name = "DungeonJournal",
    order = 20,
    -- FIELDS' keys; and the fields it is the word on, over QuestieDB's
    questFields = {
        zoneOrSort = true,
        questLevel = true,
        requiredLevel = true,
        objectivesText = true,
        requiredRaces = true,
        requiredClasses = true,
    },
    authorityFields = { requiredRaces = true, requiredClasses = true },
    getQuestField = function(questId, field)
        local read, listed = FIELDS[field], getQuests()[questId]
        return read and listed and read(listed) or nil
    end,
    getNpcField = function(npcId, field)
        local npc = getNpcs()[npcId]
        return npc and (field == "name" or field == "spawns") and npc[field] or nil
    end,
    -- Its dungeon pages, each as the dungeon it is: a wing's page joins its dungeon (Scarlet Monastery's four)
    getDungeons = function()
        local list = {}
        for key, entry in pairs(getJournal() or {}) do
            local name = isDungeonPage(key, entry) and getDungeonName(key)
            if name then
                local way, entrances = entry.entrance, {}
                local zoneId = type(way.mapID) == "number" and ns.Database.getAreaId(way.mapID)
                if zoneId and type(way.x) == "number" and type(way.y) == "number" then
                    entrances[1] = {
                        zoneId = zoneId,
                        x = math.floor(way.x * 1000 + 0.5) / 10,
                        y = math.floor(way.y * 1000 + 0.5) / 10,
                    }
                end
                list[#list + 1] = { name = name, entrances = entrances, isLearned = true }
            end
        end
        table.sort(list, function(first, second)
            return first.name < second.name
        end)
        return list
    end,
    -- The journal is the word on which quests are a dungeon's (Database.getListedDungeonId)
    getQuestDungeonName = function(questId)
        local listed = getQuests()[questId]
        return listed and listed.dungeonName or nil
    end,
    -- And on whether one is picked up inside it: its own quests', and its chains' steps'
    isStartedInside = function(questId)
        local listed = getQuests()[questId]
        if listed and type(listed.quest.startsInDungeon) == "boolean" then
            return listed.quest.startsInDungeon
        end
        local details = getNamespaceTable("QUEST_PREREQ_DETAILS")[questId]
        local marked = type(details) == "table" and details.startsInDungeon
        if type(marked) == "boolean" then
            return marked -- (false too: said outside, which an "and ... or nil" would lose)
        end
        return nil
    end,
    -- And on whether its work is inside (Necklace Recovery's, out in the dig, though Uldaman's quest)
    isWorkedInside = function(questId)
        local details = getNamespaceTable("QUEST_PREREQ_DETAILS")[questId]
        local listed = getQuests()[questId]
        local marked = type(details) == "table" and details.objectiveInDungeon
        if type(marked) ~= "boolean" then
            marked = listed and listed.quest.objectiveInDungeon
        end
        if type(marked) == "boolean" then
            return marked
        end
        return nil
    end,
    -- The storyline a quest is a step of, as the journal lists it: every step earliest first, its dungeon's quest last
    getQuestChainOf = function(questId)
        return getChains()[questId]
    end,
    -- What a quest pays, as the game paid it when the journal read it: its own value, else the quest's page's
    getQuestExperience = function(questId)
        local amount = getNamespaceTable("FOREVER_QUEST_XP_FALLBACK")[questId]
        if type(amount) ~= "number" then
            local listed = getQuests()[questId]
            amount = listed and listed.quest.liveXPFallback
        end
        return type(amount) == "number" and amount > 0 and amount or nil
    end,
    -- A quest the journal marks not needed ("OPTIONAL, not required": a lead-in, a side errand)
    isOptional = function(questId)
        local listed = getQuests()[questId]
        if not listed then
            return nil
        end
        for _, words in ipairs({ listed.quest.warning, listed.quest.note }) do
            if type(words) == "string" and words:find("OPTIONAL", 1, true) then
                return true
            end
        end
        return nil
    end,
}

-- Opening the journal on a dungeon, for the Dungeons tab's button. Its own name matching finds the dungeon however
-- the game or QuestieDB spell it ("Deadmines", "The Deadmines"); its page is opened with its own function.
---@return string? key The journal's name for the dungeon
local function findJournalKey(name)
    local namespace = rawget(_G, "ForeverDungeonJournal_NS")
    if not isAvailable() or type(name) ~= "string" then
        return nil
    end
    local journal = namespace.DB
    if journal[name] then
        return name
    end
    if type(namespace.DungeonFromInstanceName) == "function" then
        local isFine, key = pcall(namespace.DungeonFromInstanceName, name)
        return isFine and type(key) == "string" and journal[key] and key or nil
    end
    return nil
end

---@return string? key The journal's page for one of OneMoreQuest's dungeons: its own name, else the first page
---matched to it (Scarlet Monastery's Armory for the Monastery)
local function findPageOf(dungeonName)
    local journal = getJournal()
    if not journal or not ns.Database.isAvailable() then
        return nil
    end
    if journal[dungeonName] then
        return dungeonName
    end
    local keys = {}
    for key in pairs(journal) do
        keys[#keys + 1] = key
    end
    table.sort(keys) -- (the same page every time)
    for _, key in ipairs(keys) do
        if getDungeonName(key) == dungeonName then
            return key
        end
    end
    return nil
end

ns.DungeonJournal = {
    ---@return boolean isOn The journal is there, its dungeons loaded: the Dungeons tab lists its dungeons alone
    isOn = function()
        return isAvailable()
    end,
    ---@return boolean knows The journal has a page for the dungeon
    knows = function(name)
        return findJournalKey(name) ~= nil
    end,
    ---The journal's picture of a dungeon (its home page's: a loading screen, or the journal's own painting), for the
    ---Dungeons tab's cards.
    ---@return { texture: string|number, texCoord: number[]? }? art nil when the journal has none, or is not there
    getArt = function(dungeonName)
        local namespace = rawget(_G, "ForeverDungeonJournal_NS")
        local key = isAvailable() and type(dungeonName) == "string" and findPageOf(dungeonName)
        local arts = key and type(namespace.DUNGEON_HOME_ART) == "table" and namespace.DUNGEON_HOME_ART
        local texture = arts and arts[key]
        if type(texture) ~= "string" and type(texture) ~= "number" then
            return nil
        end
        local coords = type(namespace.DUNGEON_HOME_TEXCOORD) == "table" and namespace.DUNGEON_HOME_TEXCOORD[key]
        local isCoords = type(coords) == "table" and #coords == 4
        for index = 1, isCoords and 4 or 0 do
            isCoords = isCoords and type(coords[index]) == "number"
        end
        return { texture = texture, texCoord = isCoords and coords or nil }
    end,
    ---Opens the journal on the dungeon's page (its window is made the first time it opens).
    open = function(name)
        local key = findJournalKey(name)
        if not key then
            return
        end
        local namespace = rawget(_G, "ForeverDungeonJournal_NS")
        local frame = rawget(_G, "ForeverDungeonJournalFrame")
        if
            not (type(frame) == "table" and frame.IsShown and frame:IsShown())
            and type(rawget(_G, "ForeverDungeonJournal_Toggle")) == "function"
        then
            pcall(_G.ForeverDungeonJournal_Toggle)
        end
        if type(namespace.OpenBossPage) == "function" then
            pcall(namespace.OpenBossPage, key)
        end
    end,
}

-- Its line on the About page
ns.Integrations.register({
    id = "ForeverDungeonJournal",
    label = "DungeonJournal",
    addon = "ForeverDungeonJournal",
    about = "Its dungeons and their quests: a dungeon lists the quests the journal lists for it, and Forever's own dungeons are listed with their quests and entrances from the start.",
    detect = isAvailable,
    providers = { questData = questDataProvider },
})
