local addonName, ns = ...

-- Tnny's Mob Loot: drop rates of quest items, from the loot tables it ships as globals, as a "lootRates" provider
-- (Loot.lua). Registered through OneMoreQuest's public API, as the addon itself could (docs/API.md).
--   TnnysMobLoot_Forever.npc[npcId] = { "name", "itemId:percent:drops:kills,..." }   (recorded Forever kills)
--   TnnysMobLoot_Starter.npc[npcId] = { "itemId:percent[:q],...", skinning, worldDrops, "Name", ... }   (Classic estimates)
local MIN_FOREVER_KILLS = 20 -- fewer recorded kills than this say too little; the Classic estimate is used

local function getForeverLoot(npcId)
    local raw = TnnysMobLoot_Forever and TnnysMobLoot_Forever.npc and TnnysMobLoot_Forever.npc[npcId]
    if not raw then
        return nil
    end
    local drops, maxKills = {}, 0
    for part in (raw[2] or ""):gmatch("[^,]+") do
        local itemId, percent, _, kills = part:match("^(%d+):([%d%.]+):(%d+):(%d+)$")
        if itemId then
            drops[tonumber(itemId)] = { chance = tonumber(percent) / 100, isQuestOnly = false }
            maxKills = math.max(maxKills, tonumber(kills))
        end
    end
    if maxKills < MIN_FOREVER_KILLS or not next(drops) then
        return nil
    end
    return { drops = drops, source = "forever", kills = maxKills }
end

---The Classic entry counts only when its name agrees with the creature's, so a creature Forever renumbered
---never gets another one's loot.
local function getClassicLoot(npcId, npcName)
    local raw = TnnysMobLoot_Starter and TnnysMobLoot_Starter.npc and TnnysMobLoot_Starter.npc[npcId]
    if not raw then
        return nil
    end
    if npcName and raw[4] and raw[4]:lower() ~= npcName:lower() then
        return nil
    end
    local drops = {}
    for part in (raw[1] or ""):gmatch("[^,]+") do
        local itemId, percent, questFlag = part:match("^(%d+):([%d%.]+):?(q?)$")
        if itemId then
            drops[tonumber(itemId)] = { chance = tonumber(percent) / 100, isQuestOnly = questFlag == "q" }
        end
    end
    if not next(drops) then
        return nil
    end
    return { drops = drops, source = "classic" }
end

ns.PublicAPI.getOwnInterface().RegisterIntegration({
    id = "TnnysMobLoot",
    by = addonName,
    addon = "TnnysMobLoot",
    label = "Tnny's Mob Loot",
    about = "Drop rates of quest items: how many kills an item takes, and your luck so far.",
    detect = function()
        return _G.TnnysMobLoot_Forever ~= nil or _G.TnnysMobLoot_Starter ~= nil
    end,
    providers = {
        lootRates = {
            -- Forever's recorded kills where there are enough of them, else the Classic estimate
            getMobLoot = function(npcId, npcName)
                return getForeverLoot(npcId) or getClassicLoot(npcId, npcName)
            end,
        },
    },
})
