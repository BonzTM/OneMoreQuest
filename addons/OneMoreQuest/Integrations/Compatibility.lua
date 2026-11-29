local _, ns = ...

-- Getting along with other addons: the moments other addons' integrations (Integrations.lua) hear of, and what they
-- tell the map. Three kinds, defined here:
--   "moments"  told of OneMoreQuest's moments: the login settled, the window docked beside the map; placesMap says the
--              addon keeps the map where the player moved it
--   "mapView"  an addon that shows more on the map than the game's map underneath (zones joined on): how to place
--              points on it
--   "announce" an addon that tells the group quest news itself, so OneMoreQuest keeps quiet about it
--
---@class MomentsProvider
---@field onLoginSettled (fun())? A few seconds after logging in, once the screen has settled
---@field onDockChanged (fun(isDocked: boolean))? OneMoreQuest's window docked beside the windowed map, or not any more
---@field placesMap (fun(): boolean)? The addon keeps the map where the player moved it, so the game's window layout must
---not move it when OneMoreQuest makes room beside the map
---
---@class AnnounceProvider
---@field announces fun(kind: string): boolean The addon itself tells the group this kind of quest news in chat
---("objective": an objective done; "ready": a quest ready to hand in)
---
---@class MapViewProvider
---@field getMapView fun(map: table): MapView? How it shows this map; nil while it shows only the game's map
---
---@class MapView
---@field project fun(placeMapId: number, x: number, y: number, mapId: number): number?, number? A point of a zone's
---map (fractions) on the map shown, in that map's fractions (past 0 and 1 where the view reaches beyond it); nil
---where the addon cannot place it (the game's own reckoning is used then)
---@field getZoneMapIds fun(mapId: number, bounds: table): number[] The zones' maps (uiMapIds) in view
---@field getZoneMapIdAt fun(mapId: number, x: number, y: number): number? The zone's map (uiMapId) whose land is at a
---point of the map shown; nil where none is (the sea)
local Compatibility = {}
ns.Compatibility = Compatibility

local SETTLE_SECONDS = 5 -- after logging in, before onLoginSettled
local Integrations = ns.Integrations

local Clean = Integrations.Clean
-- Moments and group news take other addons' providers too (the public API): their answers are a yes or a no. A map
-- view stays OneMoreQuest's own: it hands back the map's own reckoning, which no other addon should stand in for.
Integrations.defineKind("moments", {
    policy = "notify",
    label = "Window and map",
    outside = {
        onLoginSettled = { answer = Clean.nothing },
        onDockChanged = { answer = Clean.nothing },
        placesMap = { answer = Clean.flag },
    },
})
Integrations.defineKind("mapView", { policy = "chain", required = { "getMapView" }, label = "Joined-up map" })
Integrations.defineKind("announce", {
    policy = "notify",
    required = { "announces" },
    label = "Group news",
    outside = { announces = { answer = Clean.flag, isRequired = true } },
})

Compatibility.isAddOnLoaded = ns.isAddOnLoaded

---@return boolean isPlaced Another addon keeps the map where the player put it (MapDock then keeps it there)
function Compatibility.isMapPlacedByAddOn()
    for _, provider in ipairs(Integrations.getActive("moments")) do
        if Integrations.call(provider, "placesMap") == true then
            return true
        end
    end
    return false
end

---@return boolean isAnnounced A loaded addon tells the group this kind of quest news itself
function Compatibility.isAnnouncedByAddOn(kind)
    for _, provider in ipairs(Integrations.getActive("announce")) do
        if Integrations.call(provider, "announces", kind) == true then
            return true
        end
    end
    return false
end

---@return MapView? view How another addon shows more than the game's map on this one; nil when none does
function Compatibility.getMapView(map)
    for _, provider in ipairs(Integrations.getActive("mapView")) do
        local view = Integrations.call(provider, "getMapView", map)
        if type(view) == "table" then
            return view
        end
    end
    return nil
end

---------------------------------------------------------------------------------------------------------------
-- For the providers whose map joins zones on (MapUtils' one map, OpenMap): which zones reach into the view

local ZONE_MAP_TYPE = Enum and Enum.UIMapType and Enum.UIMapType.Zone or 3
local WORLD_MAP_TYPE = Enum and Enum.UIMapType and Enum.UIMapType.World or 1
local zoneMapIdsByTop = {} -- every zone's map under a world map, worked out once

---@return number[]? mapIds Every zone's map in the world a map belongs to (empty when it has none); nil where the game
---cannot list them
function Compatibility.getWorldZoneMapIds(mapId)
    if not (C_Map and C_Map.GetMapInfo and C_Map.GetMapChildrenInfo) then
        return nil
    end
    -- Up to the world the map is part of
    local topId, info, steps = mapId, ns.Database.getMapInfo(mapId), 0
    while
        info
        and info.mapType
        and info.mapType > WORLD_MAP_TYPE
        and info.parentMapID
        and info.parentMapID > 0
        and steps < 10
    do
        topId, info, steps = info.parentMapID, ns.Database.getMapInfo(info.parentMapID), steps + 1
    end
    if not zoneMapIdsByTop[topId] then
        local mapIds = {}
        for _, child in ipairs(C_Map.GetMapChildrenInfo(topId, ZONE_MAP_TYPE, true) or {}) do
            mapIds[#mapIds + 1] = child.mapID
        end
        zoneMapIdsByTop[topId] = mapIds
    end
    return zoneMapIdsByTop[topId]
end

---@param zoneMapIds number[] The zones to look through (Compatibility.getWorldZoneMapIds)
---@param bounds { left: number, right: number, top: number, bottom: number } The view, in the shown map's fractions
---@param project fun(placeMapId: number, x: number, y: number, mapId: number): number?, number? The provider's MapView.project
---@return number[] mapIds Those whose maps, placed on the map shown by project, reach into the view
function Compatibility.getZoneMapIdsInView(zoneMapIds, mapId, bounds, project)
    local mapIds = {}
    for _, zoneMapId in ipairs(zoneMapIds) do
        local left, top = project(zoneMapId, 0, 0, mapId)
        local right, bottom = project(zoneMapId, 1, 1, mapId)
        if
            left
            and top
            and right
            and bottom
            and left <= bounds.right
            and right >= bounds.left
            and top <= bounds.bottom
            and bottom >= bounds.top
        then
            mapIds[#mapIds + 1] = zoneMapId
        end
    end
    return mapIds
end

---------------------------------------------------------------------------------------------------------------

---OneMoreQuest's window docked beside the map, or not: now, and again a moment later for what other addons place
---as the map settles.
function Compatibility.handleDockChanged(isDocked)
    Integrations.notify("moments", "onDockChanged", isDocked)
    if C_Timer then
        C_Timer.After(0, function()
            Integrations.notify("moments", "onDockChanged", isDocked)
        end)
    end
end

function Compatibility.create()
    if C_Timer then
        C_Timer.After(SETTLE_SECONDS, function()
            Integrations.notify("moments", "onLoginSettled")
        end)
    end
end

ns.registerModule({ name = "Compatibility", create = Compatibility.create })
