local addonName, ns = ...

-- TomTom: waypoints go to its arrow, as a "waypoints" provider (Waypoints.lua). Registered through OneMoreQuest's
-- public API, as TomTom itself could (docs/API.md).
ns.PublicAPI.getOwnInterface().RegisterIntegration({
    id = "TomTom",
    by = addonName,
    addon = "TomTom",
    label = "TomTom",
    about = "Waypoints to quests go to TomTom's arrow.",
    detect = function()
        return type(_G.TomTom) == "table" and type(_G.TomTom.AddWaypoint) == "function"
    end,
    providers = {
        waypoints = {
            menuLabel = "Set a TomTom waypoint",
            set = function(uiMapId, x, y, title)
                return _G.TomTom:AddWaypoint(uiMapId, x, y, {
                    title = title,
                    from = "OneMoreQuest",
                    persistent = false,
                    minimap = true,
                    world = true,
                    crazy = true,
                })
            end,
            clear = function(handle)
                if _G.TomTom.RemoveWaypoint then
                    _G.TomTom:RemoveWaypoint(handle)
                end
            end,
        },
    },
})
