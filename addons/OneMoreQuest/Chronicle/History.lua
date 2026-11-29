local _, ns = ...

-- The character's quest history, from every source that keeps one: OneMoreQuest's own chronicle, other addons'
-- (Questie's journey), and the game's own record of completed quests. Each source is a provider; their records
-- are merged into one history, which the chronicle's pages read.
--
-- A quest found in more than one provider is one entry: the most trusted provider's record (the lowest order) is the
-- entry, and fields it has no value for are filled in from the others (when the quest was accepted, at what level).
-- A record with a date and another without (the game's list says only "done") are the same hand-in; two dated ones are
-- the same within MATCH_SECONDS of each other, else two hand-ins of a quest done again (a repeatable one).
local History = {}
ns.History = History

local MATCH_SECONDS = 15 * 60
-- What another provider may fill in on an entry that has no value for it; the rest is the entry's own
local FILLABLE = { "acceptedAt", "turnedInAt", "acceptedLevel", "playerLevel", "duration" }

---@class HistoryProvider
---@field name string The source's name: "OneMoreQuest", "Questie", "Game"
---@field order number Lower is more trusted: its record is the entry, the others only fill in
---@field isAvailable (fun(): boolean)? Whether it has anything now; without it, always
---@field getCompletions fun(): table[] Each hand-in: questId, and what it knows (turnedInAt, acceptedAt, playerLevel,
---acceptedLevel, duration, experience, money, ...); turnedInAt nil for one known only as done
---@field getLevelUps (fun(): { level: number, at: number }[])? When each level was reached

local merged -- { entries, undated, levelUps }, worked out when first asked after a change
local Integrations = ns.Integrations

---Forgets the merged history: a provider's records changed (a quest handed in, another addon's history read).
function History.invalidate()
    merged = nil
end

-- The providers are integrations' (Integrations.lua), of the kind "history": OneMoreQuest's own chronicle, the copy of
-- Questie's journey, the game's list of completed quests. All of them are read, most trusted first (their order).
-- Another addon's history (the public API) is copied record by record: a quest and the numbers known of it, nothing
-- else, then read as the chronicle reads an imported record. It is trusted after OneMoreQuest's own chronicle and
-- Questie's journey, before the game's bare list.
local OUTSIDE_ORDER = 50
local MAX_OUTSIDE_RECORDS = 20000
local MAX_LEVEL = 100
local RECORD_NUMBERS = { "turnedInAt", "acceptedAt", "duration", "experience", "money" }
local RECORD_LEVELS = { "playerLevel", "acceptedLevel" }

---@return number? value A whole number from 0 up to the limit, nil for anything else
local function cleanCount(value, limit)
    if type(value) == "number" and value >= 0 and value <= limit then
        return math.floor(value)
    end
    return nil
end

---@return table? record One hand-in of another addon's, in the shape read here; nil when it names no quest
local function cleanRecord(given)
    if type(given) ~= "table" or not cleanCount(given.questId, 10000000) or given.questId < 1 then
        return nil
    end
    local record = { questId = math.floor(given.questId) }
    for _, key in ipairs(RECORD_NUMBERS) do
        record[key] = cleanCount(given[key], 1e12)
    end
    for _, key in ipairs(RECORD_LEVELS) do
        record[key] = cleanCount(given[key], MAX_LEVEL)
    end
    return ns.Chronicle and ns.Chronicle.readAsEntry(record) or record
end

---@return table[] records Another addon's hand-ins, copied; what is no record is left out
local function cleanCompletions(given)
    local records = {}
    if type(given) ~= "table" then
        return records
    end
    -- (at most so many entries read, records or not: a huge list is not walked to its end)
    for index, record in ipairs(given) do
        if index > MAX_OUTSIDE_RECORDS then
            break
        end
        records[#records + 1] = cleanRecord(record)
    end
    return records
end

---@return table[] levelUps Another addon's level-ups, copied: { level, at }
local function cleanLevelUps(given)
    local ups = {}
    for index, up in ipairs(type(given) == "table" and given or {}) do
        if index > MAX_LEVEL * 2 then
            break -- (a level-up a level, and a few over: no more read)
        end
        if type(up) == "table" then
            local level, at = cleanCount(up.level, MAX_LEVEL), cleanCount(up.at, 1e12)
            if level and at then
                ups[#ups + 1] = { level = level, at = at }
            end
        end
    end
    return ups
end

Integrations.defineKind("history", {
    policy = "merge",
    label = "Quest history",
    required = { "getCompletions" },
    onChange = History.invalidate,
    outside = {
        getCompletions = { answer = cleanCompletions, isRequired = true },
        getLevelUps = { answer = cleanLevelUps },
    },
    ---An outside history is known by its integration's id, and trusted after OneMoreQuest's own
    prepare = function(provider, descriptor)
        provider.name, provider.order = descriptor.id, OUTSIDE_ORDER
    end,
})

---@return HistoryProvider[] providers Those that have something now, most trusted first
local function getAvailableProviders()
    return Integrations.getActive("history")
end

-- A merged entry reads as its most trusted record, with the fields others filled in on top
local function createEntry(record, source)
    local entry = setmetatable({ sources = { source } }, { __index = record })
    entry.record = record
    return entry
end

---@return boolean isSame A record is the same hand-in as an entry already merged
local function isSameHandIn(entry, record)
    local first, second = entry.turnedInAt, record.turnedInAt
    if not first or not second then
        return true -- one of them knows only that it was done
    end
    return math.abs(first - second) <= MATCH_SECONDS
end

---@return table? entry The merged entry a provider's record is the same hand-in as, one that provider has not
---matched yet
local function findMatch(byQuest, record, providerName)
    for _, entry in ipairs(record.questId and byQuest[record.questId] or {}) do
        if not entry.isMatchedBy or not entry.isMatchedBy[providerName] then
            if isSameHandIn(entry, record) then
                return entry
            end
        end
    end
    return nil
end

---Known to a more trusted provider already: only what it lacks is taken from this one.
local function fillIn(match, record, providerName)
    for _, key in ipairs(FILLABLE) do
        if match[key] == nil and record[key] ~= nil then
            rawset(match, key, record[key])
        end
    end
    match.isMatchedBy = match.isMatchedBy or {}
    match.isMatchedBy[providerName] = true
    match.sources[#match.sources + 1] = providerName
end

---@return table[] records A provider's hand-ins, or none when it fails
local function readCompletions(provider)
    local records = Integrations.call(provider, "getCompletions")
    return type(records) == "table" and records or {}
end

---Every provider's records, merged into entries (and indexed by quest in byQuest), most trusted first.
---@return table[] entries
---@return table levelUps From the first provider that keeps them
local function mergeProviders()
    local entries, byQuest, levelUps = {}, {}, {}
    for _, provider in ipairs(getAvailableProviders()) do
        for _, record in ipairs(readCompletions(provider)) do
            local questId = record.questId
            local match = findMatch(byQuest, record, provider.name)
            if match then
                fillIn(match, record, provider.name)
            elseif questId then
                local entry = createEntry(record, provider.name)
                entry.isMatchedBy = { [provider.name] = true }
                byQuest[questId] = byQuest[questId] or {}
                table.insert(byQuest[questId], entry)
                entries[#entries + 1] = entry
            end
        end
        if provider.getLevelUps and #levelUps == 0 then
            local ups = Integrations.call(provider, "getLevelUps")
            levelUps = type(ups) == "table" and ups or levelUps
        end
    end
    return entries, levelUps
end

local function merge()
    local entries, levelUps = mergeProviders()
    local dated, undated = {}, {}
    for _, entry in ipairs(entries) do
        if entry.turnedInAt then
            dated[#dated + 1] = entry
        else
            undated[#undated + 1] = entry
        end
    end
    -- Oldest first, as the chronicle has always kept them; the same moment in the order the providers gave them
    for index, entry in ipairs(dated) do
        rawset(entry, "position", index)
    end
    table.sort(dated, function(first, second)
        if first.turnedInAt ~= second.turnedInAt then
            return first.turnedInAt < second.turnedInAt
        end
        return first.position < second.position
    end)
    return { entries = dated, undated = undated, levelUps = levelUps }
end

local function getMerged()
    merged = merged or merge()
    return merged
end

---@return table[] entries Every hand-in with a date, from all providers, oldest first. Each reads as its most trusted
---record (sources lists every provider that knew it; record is that most trusted one)
function History.getEntries()
    return getMerged().entries
end

---@return table[] entries Quests known only as done, without a date (the game's own record, for those no provider
---dates), each with its questId
function History.getUndated()
    return getMerged().undated
end

---@return { level: number, at: number }[] levelUps When each level was reached, from the first provider that keeps it
function History.getLevelUps()
    return getMerged().levelUps
end

---@return string[] names The providers that have something now, most trusted first
function History.getSourceNames()
    local names = {}
    for _, provider in ipairs(getAvailableProviders()) do
        names[#names + 1] = provider.name
    end
    return names
end

-- The game's own record: which quests are done, without dates. The least trusted: it only says "done"
local gameHistory = {
    name = "Game",
    order = 90,
    getCompletions = function()
        local records = {}
        if C_QuestLog and C_QuestLog.GetAllCompletedQuestIDs then
            for _, questId in ipairs(C_QuestLog.GetAllCompletedQuestIDs() or {}) do
                records[#records + 1] = { questId = questId }
            end
        elseif GetQuestsCompleted then
            for questId in pairs(GetQuestsCompleted() or {}) do
                records[#records + 1] = { questId = questId }
            end
        end
        return records
    end,
}
Integrations.register({
    id = "OneMoreQuest:GameHistory",
    label = "The game's completed quests",
    isInternal = true,
    providers = { history = gameHistory },
})
