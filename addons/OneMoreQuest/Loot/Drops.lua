local _, ns = ...

-- Where a quest item drops and how often: the one place the quest page, the map, the tracker, the kill counter
-- and the profit estimate get it from, so they always agree. A drop chance is the quest database's rate for
-- quest items, else the loot table's (Tnny's Mob Loot). The creature worth hunting is the likeliest one in the
-- zone worth going to (the player's own, else the nearest that fits their level), not the likeliest anywhere,
-- which may be twenty levels up on another continent.
local Drops = {}
ns.Drops = Drops

local HIGH_LEVEL_MARGIN = 8 -- a zone whose weakest creature is more levels above the player than this is for later
local MAX_SHADED_SOURCES = 3 -- creatures in a zone with a colour each; the rest share one
local MIN_CHANCE = 0.01 -- for counting kills: a rarer drop than this would ask for an absurd number of them
local CACHE_SECONDS = 10
-- ...and for this long while the player stands where the zones were worked out from (within STILL_YARDS): their
-- order goes by how far each is, which only walking changes. Looking at the map is standing still, and there the
-- quest window, the map's marks and a tooltip under the cursor all ask, at every map dragged into view; worked out
-- anew every few seconds, an item a hundred creatures drop was most of a redraw.
local STILL_CACHE_SECONDS, STILL_YARDS = 120, 15

local zonesCache = {} -- [itemId:level:zoneId] = { zones, time, where the player stood, who answered }

---Chance that one kill of a creature drops an item: the quest database's rate for quest items, else the loot
---table's.
---@return number? chance 0 to 1; nil when not known
function Drops.getChance(itemId, npcId)
    local chance = ns.Database.getItemDropChance(itemId, npcId)
    if chance then
        return chance
    end
    local loot = ns.Loot.getMobLoot(npcId)
    local drop = loot and loot.drops[itemId]
    return drop and drop.chance or nil
end

local MAX_UNIQUE_SPAWNS = 2 -- a creature with no more spawn points than this is one of a kind (Fozruk, a boss)
local isUniqueCache = {}

---@return boolean isForEveryone A creature's quest drops go to every party member on the quest, not round them: so
---it is for a one-of-a-kind creature (a named one, a boss), or a group could never all finish its quest
function Drops.isForEveryone(npcId)
    if not npcId then
        return false
    end
    if isUniqueCache[npcId] == nil then
        -- Counted in the database's own spawns, not in places: a creature inside a dungeon has its spawns there as
        -- one place per entrance, so every creature in a dungeon looked one of a kind... and none shared its drops
        local count = 0
        for _, points in pairs(ns.Database.getNpcField(npcId, "spawns") or {}) do
            count = count + (type(points) == "table" and #points or 0)
        end
        local isUnique = count > 0 and count <= MAX_UNIQUE_SPAWNS
        if not ns.Database.isAvailable() then
            return isUnique -- (not kept until the database is there to ask)
        end
        isUniqueCache[npcId] = isUnique
    end
    return isUniqueCache[npcId]
end

---@return boolean isDropped The creature is one the database says drops the item
function Drops.isDroppedBy(itemId, npcId)
    for _, sourceNpcId in ipairs(ns.Database.getItemField(itemId, "npcDrops") or {}) do
        if sourceNpcId == npcId then
            return true
        end
    end
    return false
end

-- An item a vendor sells, a profession makes or a herb or ore node gives is got so, not hunted: "bring me a Healing
-- Potion" means buy it or make it, not kill one of the some 600 kinds of humanoid that drop one now and then, and
-- their spawns (and the treasure chests that may hold one) only bury the map. The to do says how to get such an
-- item instead: where its herb or ore grows, its vendors the player can deal with (not the other faction's: Ice Cold
-- Milk has 163 vendors), the profession that makes it. A quest's own item (class 12) keeps every source: its drops
-- are the quest's.
local QUEST_ITEM_CLASS = 12
local NONE = {}
-- [itemId] = { npcIds, objectIds, vendorIds, isSold, isGotOtherwise, and what it was read from: the database's lists
-- and the player's faction }
local huntingCache = {}

---@return number[] vendorIds The vendors the player can deal with (Database.isNpcFriendly)
local function getFriendlyVendorIds(vendorIds)
    local friendlyIds = {}
    for _, vendorId in ipairs(vendorIds) do
        if ns.Database.isNpcFriendly(vendorId) then
            friendlyIds[#friendlyIds + 1] = vendorId
        end
    end
    return friendlyIds
end

---@return { npcIds: number[], objectIds: number[], vendorIds: number[], isSold: boolean, isGotOtherwise: boolean }
local function getHunting(itemId)
    local get = ns.Database.getItemField
    local npcIds, objectIds = get(itemId, "npcDrops") or NONE, get(itemId, "objectDrops") or NONE
    local allVendorIds, class = get(itemId, "vendors") or NONE, get(itemId, "class")
    local faction = ns.Database.getPlayerFaction()
    local known = huntingCache[itemId]
    -- Kept while the database gives the same (it keeps what it read; the tests change it), to the same side
    if
        known
        and known.fromNpcIds == npcIds
        and known.fromObjectIds == objectIds
        and known.fromVendorIds == allVendorIds
        and known.class == class
        and known.faction == faction
    then
        return known
    end
    local isQuestItem = class == QUEST_ITEM_CLASS
    local vendorIds = getFriendlyVendorIds(allVendorIds)
    local isSold = not isQuestItem and #vendorIds > 0
    local nodeIds = {}
    for _, objectId in ipairs(objectIds) do
        if ns.GatheringSpots and ns.GatheringSpots.getNodeKind(objectId) then
            nodeIds[#nodeIds + 1] = objectId
        end
    end
    local isGotOtherwise = not isQuestItem and (isSold or ns.Crafting.getRecipe(itemId) ~= nil or #nodeIds > 0)
    local hunting = {
        npcIds = isGotOtherwise and NONE or npcIds,
        objectIds = isGotOtherwise and NONE or objectIds,
        nodeIds = nodeIds,
        vendorIds = vendorIds,
        isSold = isSold,
        isGotOtherwise = isGotOtherwise,
        fromNpcIds = npcIds,
        fromObjectIds = objectIds,
        fromVendorIds = allVendorIds,
        class = class,
        faction = faction,
    }
    huntingCache[itemId] = hunting
    return hunting
end

---@return number[] npcIds The creatures worth hunting for an item: every one that drops it, none for an item got
---otherwise (sold, made, gathered). Not to be changed.
function Drops.getNpcIds(itemId)
    return getHunting(itemId).npcIds
end

---@return number[] objectIds The objects worth going to for an item: every one that holds it, none for an item got
---otherwise (its herb and ore nodes are said in words, not marked: getNodeIds). Not to be changed.
function Drops.getObjectIds(itemId)
    return getHunting(itemId).objectIds
end

---@return number[] nodeIds The herb and ore nodes that give the item (GatheringSpots.getNodeKind). Not to be changed.
function Drops.getNodeIds(itemId)
    return getHunting(itemId).nodeIds
end

---@return boolean isSold A vendor the player can deal with sells the item, and it is not a quest's own: the vendors
---are where to get it
function Drops.isSold(itemId)
    return getHunting(itemId).isSold
end

---@return number[] vendorIds The item's vendors the player can deal with (not the other faction's). Not to be changed.
function Drops.getVendorIds(itemId)
    return getHunting(itemId).vendorIds
end

-- An item this many vendors sell is in nearly every town (Ice Cold Milk at 84 innkeepers, grocers and butchers): what
-- kind of vendor has it says more than any one of them, and marking them all would bury the map again
local MIN_WIDELY_SOLD = 10
local MAX_NAMED_KINDS = 2

---@return string? kind A vendor's kind as the database's subname has it, a trailing " Vendor" left off ("General
---Goods Vendor" and "General Goods" are one)
local function getVendorKind(vendorId)
    local subName = ns.Database.getNpcField(vendorId, "subName")
    if type(subName) ~= "string" or subName == "" then
        return nil
    end
    return (subName:gsub(" Vendor$", ""))
end

---@return string[] kinds The commonest kinds among the vendors, most vendors first
local function findVendorKinds(vendorIds)
    local counts, kinds = {}, {}
    for _, vendorId in ipairs(vendorIds) do
        local kind = getVendorKind(vendorId)
        if kind then
            if not counts[kind] then
                kinds[#kinds + 1] = kind
            end
            counts[kind] = (counts[kind] or 0) + 1
        end
    end
    table.sort(kinds, function(first, second)
        if counts[first] ~= counts[second] then
            return counts[first] > counts[second]
        end
        return first < second
    end)
    for index = #kinds, MAX_NAMED_KINDS + 1, -1 do
        kinds[index] = nil
    end
    return kinds
end

---@return string[]? kinds For an item sold in nearly every town, the kinds of vendor that sell it most ("Innkeeper",
---"General Goods"): the to do names these instead of one vendor, and the map marks none. Nil for an item few sell, or
---none the player can deal with. Not to be changed.
function Drops.getWidelySoldKinds(itemId)
    local hunting = getHunting(itemId)
    if not hunting.isSold or #hunting.vendorIds < MIN_WIDELY_SOLD then
        return nil
    end
    hunting.vendorKinds = hunting.vendorKinds or findVendorKinds(hunting.vendorIds)
    return hunting.vendorKinds
end

---@return boolean isGotOtherwise The item is bought, made or gathered, not hunted (getNpcIds is empty for it)
function Drops.isGotOtherwise(itemId)
    return getHunting(itemId).isGotOtherwise
end

-- A rate this small is noise in the loot records, not a drop (a Strigid Owl with a spider's leg, once in 2,400
-- kills): by itself it makes no creature one to kill for the item. One the database names as a source stays.
local NOISE_CHANCE = 0.001

---@return boolean isWorth The creature is worth killing for the item: one that drops it, by the database or the loot
---table (at a rate that is more than noise), and the item is not one got otherwise
function Drops.isHuntedFrom(itemId, npcId)
    if getHunting(itemId).isGotOtherwise then
        return false
    end
    local chance = Drops.getChance(itemId, npcId)
    return (chance ~= nil and chance >= NOISE_CHANCE) or Drops.isDroppedBy(itemId, npcId)
end

---@class DropSource
---@field npcId number? For a creature
---@field objectId number? For an object, such as a chest or a plant
---@field name string
---@field chance number? 0 to 1
---@field minLevel number?
---@field maxLevel number?
---@field places table[] Its spawn points; in a DropZone, only those in that zone
---@field shade number? In a DropZone: its colour there, 1 to 3, or 4 shared by the rest

---Each creature and object worth going to for an item (getNpcIds, getObjectIds), with its drop chance, levels and
---places.
---@return DropSource[] sources
function Drops.getSources(itemId)
    local sources = {}
    for _, npcId in ipairs(Drops.getNpcIds(itemId)) do
        local places = {}
        ns.Location.addNpcPlaces(places, npcId)
        sources[#sources + 1] = {
            npcId = npcId,
            name = ns.Database.getNpcField(npcId, "name") or ns.L("a creature"),
            places = places,
            chance = Drops.getChance(itemId, npcId),
            minLevel = ns.Database.getNpcField(npcId, "minLevel"),
            maxLevel = ns.Database.getNpcField(npcId, "maxLevel"),
        }
    end
    for _, objectId in ipairs(Drops.getObjectIds(itemId)) do
        local places = {}
        ns.Location.addObjectPlaces(places, objectId)
        sources[#sources + 1] = {
            objectId = objectId,
            name = ns.Database.getObjectField(objectId, "name") or ns.L("an object"),
            places = places,
        }
    end
    return sources
end

local function isLikelier(first, second)
    if (first.chance or -1) ~= (second.chance or -1) then
        return (first.chance or -1) > (second.chance or -1)
    end
    return first.name < second.name
end

---@class DropZone
---@field zoneId number
---@field name string
---@field sources DropSource[] Likeliest first
---@field places table[]
---@field minLevel number?
---@field maxLevel number?
---@field isPlayerZone boolean
---@field isTooHigh boolean Its creatures are well above the player
---@field isDungeon boolean
---@field distance number? Yards to its nearest place, nil on another continent

---Adds a creature or object to a zone's sources. Two of the same name are one (the database has two "Abercrombie's
---Crate" objects): their places together, the likelier chance, one line on the page and one colour on the map.
local function addZoneSource(zone, source, places)
    local known = zone.sourceByName[source.name]
    if known then
        for _, place in ipairs(places) do
            known.places[#known.places + 1] = place
        end
        if source.chance and (not known.chance or source.chance > known.chance) then
            known.chance = source.chance
        end
        return
    end
    known = {
        npcId = source.npcId,
        objectId = source.objectId,
        name = source.name,
        chance = source.chance,
        minLevel = source.minLevel,
        maxLevel = source.maxLevel,
        places = places,
    }
    zone.sourceByName[source.name] = known
    zone.sources[#zone.sources + 1] = known
end

local function composeZones(itemId, player, playerLevel)
    local zonesById, zones = {}, {}
    for _, source in ipairs(Drops.getSources(itemId)) do
        local placesByZone = {}
        for _, place in ipairs(source.places) do
            local zoneId = place.groupZoneId
            if zoneId then
                placesByZone[zoneId] = placesByZone[zoneId] or {}
                table.insert(placesByZone[zoneId], place)
            end
        end
        for zoneId, places in pairs(placesByZone) do
            local zone = zonesById[zoneId]
            if not zone then
                zone = {
                    zoneId = zoneId,
                    name = ns.Database.getZoneName(zoneId),
                    sources = {},
                    sourceByName = {}, -- (addZoneSource)
                    places = {},
                    isDungeon = ns.Database.getDungeon(zoneId) ~= nil,
                }
                zonesById[zoneId] = zone
                zones[#zones + 1] = zone
            end
            addZoneSource(zone, source, places)
            for _, place in ipairs(places) do
                zone.places[#zone.places + 1] = place
            end
            if source.minLevel then
                zone.minLevel = math.min(zone.minLevel or source.minLevel, source.minLevel)
                zone.maxLevel =
                    math.max(zone.maxLevel or source.maxLevel or source.minLevel, source.maxLevel or source.minLevel)
            end
        end
    end
    for _, zone in ipairs(zones) do
        table.sort(zone.sources, isLikelier)
        for index, source in ipairs(zone.sources) do
            source.shade = math.min(index, MAX_SHADED_SOURCES + 1)
        end
        zone.isPlayerZone = zone.zoneId == player.zoneId
        zone.isTooHigh = not zone.isPlayerZone and (zone.minLevel or 0) > playerLevel + HIGH_LEVEL_MARGIN
        zone.distance = ns.Geometry.getNearest(zone.places, player.position, ns.Database.getUiMapId)
    end
    table.sort(zones, function(first, second)
        if first.isPlayerZone ~= second.isPlayerZone then
            return first.isPlayerZone
        end
        if first.isTooHigh ~= second.isTooHigh then
            return second.isTooHigh
        end
        if first.isTooHigh then
            if (first.minLevel or 0) ~= (second.minLevel or 0) then
                return (first.minLevel or 0) < (second.minLevel or 0)
            end
        elseif (first.distance ~= nil) ~= (second.distance ~= nil) then
            return first.distance ~= nil
        elseif first.distance and first.distance ~= second.distance then
            return first.distance < second.distance
        end
        return first.name < second.name
    end)
    return zones
end

---The zones an item drops in, in the order worth going: the player's own zone, then zones whose creatures fit
---the player's level, nearest first, then zones for much higher levels, lowest first. In each zone its
---creatures, likeliest first, the first few with a colour each and the rest sharing one, as their spawn points
---are drawn on that zone's map. Kept for a few seconds, as the page, the map and the tracker all ask; longer while
---the player stands still.
---@return DropZone[] zones
function Drops.getZones(itemId)
    local player = ns.Model.getPlayer()
    local playerLevel = UnitLevel and UnitLevel("player") or 1
    local cacheKey = itemId .. ":" .. playerLevel .. ":" .. tostring(player.zoneId)
    local now = GetTime and GetTime() or 0
    local cached = zonesCache[cacheKey]
    local position = player.position
    if cached then
        local age = now - cached.time
        if age < CACHE_SECONDS then
            return cached.zones
        end
        if
            age < STILL_CACHE_SECONDS
            and position
            and cached.north
            and cached.continentId == position.continentId
            and ns.Geometry.getDistance(cached.north, cached.west, position.north, position.west) <= STILL_YARDS
            and cached.providersKey == ns.Database.getProvidersKey()
        then
            return cached.zones
        end
    end
    local zones = composeZones(itemId, player, playerLevel)
    zonesCache[cacheKey] = {
        zones = zones,
        time = now,
        continentId = position and position.continentId,
        north = position and position.north,
        west = position and position.west,
        providersKey = ns.Database.getProvidersKey(),
    }
    return zones
end

---The creature to hunt for an item: the likeliest with a known chance in the first zone worth going to; else
---the likeliest anywhere.
---@return DropSource? source With its npcId and chance; nil when no creature's chance is known
---@return boolean hasUnknownChance Creatures drop it, but how often is not known
function Drops.getHuntedSource(itemId)
    local zones = Drops.getZones(itemId)
    local best, hasCreature
    for _, zone in ipairs(zones) do
        for _, source in ipairs(zone.sources) do
            hasCreature = hasCreature or source.npcId ~= nil
            if source.npcId and source.chance then
                if not zone.isTooHigh then
                    return source, false
                end
                if not best or source.chance > best.chance then
                    best = source
                end
            end
        end
    end
    return best, best == nil and hasCreature == true
end

---@return number kills About how many kills a number of drops takes at a drop chance
function Drops.getKillsFor(dropCount, chance)
    return dropCount / math.max(chance, MIN_CHANCE)
end

---@return string text A drop chance as a player reads it: "25%", or "0.5%" for the rare ones
function Drops.formatChance(chance)
    if chance >= 0.01 then
        return string.format("%d%%", math.floor(chance * 100 + 0.5))
    end
    return string.format("%.1f%%", chance * 100)
end

---Forgets the zones worked out, for when loot tables or the player's place may have changed.
function Drops.reset()
    zonesCache, isUniqueCache = {}, {}
end
