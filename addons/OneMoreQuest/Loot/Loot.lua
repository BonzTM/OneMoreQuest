local _, ns = ...

-- What creatures drop, from a loot addon's tables (Tnny's Mob Loot's: Integrations, TnnysMobLoot.lua). OneMoreQuest
-- bundles no loot data of its own.
local Loot = {}
ns.Loot = Loot

-- What creatures drop comes from integrations (Integrations.lua) of the kind "lootRates": Tnny's Mob Loot's tables,
-- or another addon's, asked in order. What was read is kept until they change.
---@class LootRatesProvider
---@field getMobLoot fun(npcId: number, npcName: string?): { drops: table<number, { chance: number, isQuestOnly: boolean }>, source: string, kills: number? }?
---What the creature drops, with each item's chance; nil when it knows nothing of it

local lootByNpcId = {}

---Forgets what was read, for when the loot tables may have changed.
function Loot.reset()
    lootByNpcId = {}
end

local MAX_OUTSIDE_DROPS = 200 -- items one creature's answer from another addon may list
local MAX_ITEM_ID = 2 ^ 31 - 1 -- (the game's item ids: whole numbers below it; another is asked of the game as none)

---@return boolean isDrop One item of another addon's answer, in the shape read here: a chance from 0 to 1
local function isOutsideDrop(itemId, drop)
    return type(itemId) == "number"
        and itemId > 0
        and itemId <= MAX_ITEM_ID
        and itemId % 1 == 0
        and type(drop) == "table"
        and type(drop.chance) == "number"
        and drop.chance >= 0
        and drop.chance <= 1
end

---@return table? loot Another addon's answer (through the public API) copied in the shape read here; nil when it is
---not one, or lists no drop
local function cleanOutsideLoot(loot)
    if type(loot) ~= "table" or type(loot.drops) ~= "table" then
        return nil
    end
    local drops, count = {}, 0
    for itemId, drop in pairs(loot.drops) do
        if count >= MAX_OUTSIDE_DROPS then
            break -- (a huge table is not walked to its end)
        end
        if isOutsideDrop(itemId, drop) then
            drops[itemId] = { chance = drop.chance, isQuestOnly = drop.isQuestOnly == true }
            count = count + 1
        end
    end
    if count == 0 then
        return nil
    end
    local isKillCount = type(loot.kills) == "number" and loot.kills >= 0 and loot.kills < 1e9 -- (not NaN, not inf)
    local kills = isKillCount and math.floor(loot.kills) or nil
    return { drops = drops, source = ns.Integrations.cleanText(loot.source, 16) or "outside", kills = kills }
end

ns.Integrations.defineKind("lootRates", {
    policy = "chain",
    label = "Drop rates",
    required = { "getMobLoot" },
    -- (what a kill is worth is worked out from drop rates too: Profit.reset forgets those and the loot read)
    onChange = function()
        ns.Profit.reset()
    end,
    outside = { getMobLoot = { answer = cleanOutsideLoot } },
})

---@return boolean hasData A loot table is installed (an integration of the kind is in play)
function Loot.hasData()
    return #ns.Integrations.getActive("lootRates") > 0
end

---@return table? loot A provider's answer, when it is the shape asked for
local function askLoot(npcId)
    local npcName = ns.Database.getNpcField(npcId, "name")
    for _, provider in ipairs(ns.Integrations.getActive("lootRates")) do
        local loot = ns.Integrations.call(provider, "getMobLoot", npcId, npcName)
        if type(loot) == "table" and type(loot.drops) == "table" then
            return loot
        end
    end
    return nil
end

---@return { drops: table<number, { chance: number, isQuestOnly: boolean }>, source: string, kills: number? }? loot
---nil when nothing is known about the creature
function Loot.getMobLoot(npcId)
    local loot = lootByNpcId[npcId]
    if loot == nil then
        loot = askLoot(npcId) or false
        lootByNpcId[npcId] = loot
    end
    return loot or nil
end
