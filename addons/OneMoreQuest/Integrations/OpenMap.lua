local _, ns = ...

-- OpenMap: one seamless world map, every zone joined onto the next. The game's map stays underneath and follows the
-- view, so on it OneMoreQuest's marks would show only that one zone's, however much of its neighbours is in view.
-- OpenMap's own API (OpenMapAPI, major version 1) places any zone's point on the map underneath, as its joined-on
-- art has it, and says which zone lies at a point. With those, the marks of every zone in view are drawn, each where
-- OpenMap draws its land; and as the view pans past what was drawn, they are drawn again.
-- OpenMap also draws an icon of its own for every quest of the log, tracked or not, on every zone but the one the
-- game's map is on ("Quests from every zone"): over OneMoreQuest's marks of the tracked ones, and gone for the others
-- as their zone comes under the map (the game's own pins take over there, which OneMoreQuest hides). Once, as the
-- login settles, the player is asked whether to turn that off (its own setting, which it reads as it draws). That
-- one switch aside, only OpenMap's API is read: nothing else of OpenMap's is changed.
local POPUP = "ONE_MORE_QUEST_OPENMAP"
local OWNER = {} -- our key for OpenMap's callbacks
local ZONE_SAMPLES = 6 -- points across and down the view where OpenMap is asked which zone is there
local isHooked = false

local function getApi()
    local api = _G.OpenMapAPI
    if
        type(api) == "table"
        and api.major == 1
        and type(api.IsStitched) == "function"
        and type(api.WorldFromMap) == "function"
        and type(api.MapFromWorld) == "function"
    then
        return api
    end
    return nil
end

---A point of one zone's map on the map underneath, through OpenMap's joined-on world.
local function project(placeMapId, x, y, mapId)
    local api = getApi()
    if not api then
        return nil, nil
    end
    local u, v = api.WorldFromMap(placeMapId, x, y)
    if not u or not v then
        return nil, nil
    end
    return api.MapFromWorld(mapId, u, v)
end

---The zones in view: every zone of the world whose map, placed as OpenMap draws it, reaches into the view; where
---the game cannot list the zones, OpenMap is asked which zone lies at points spread across it instead.
---@return number[] mapIds
local function getZoneMapIds(mapId, bounds)
    local api = getApi()
    local mapIds, isListed = {}, {}
    if not api then
        return mapIds
    end
    local worldZoneMapIds = ns.Compatibility.getWorldZoneMapIds(mapId)
    if worldZoneMapIds and #worldZoneMapIds > 0 then
        return ns.Compatibility.getZoneMapIdsInView(worldZoneMapIds, mapId, bounds, project)
    end
    if type(api.MapAt) ~= "function" then
        return mapIds
    end
    for row = 0, ZONE_SAMPLES do
        for column = 0, ZONE_SAMPLES do
            local x = bounds.left + (bounds.right - bounds.left) * column / ZONE_SAMPLES
            local y = bounds.top + (bounds.bottom - bounds.top) * row / ZONE_SAMPLES
            local u, v = api.WorldFromMap(mapId, x, y)
            local zoneMapId = u and v and api.MapAt(u, v)
            if type(zoneMapId) == "number" and not isListed[zoneMapId] then
                isListed[zoneMapId] = true
                mapIds[#mapIds + 1] = zoneMapId
            end
        end
    end
    return mapIds
end

---@return number? mapId The zone whose land OpenMap draws at a point of the map underneath
local function getZoneMapIdAt(mapId, x, y)
    local api = getApi()
    if not api or type(api.MapAt) ~= "function" then
        return nil
    end
    local u, v = api.WorldFromMap(mapId, x, y)
    return u and v and api.MapAt(u, v) or nil
end

local VIEW = { project = project, getZoneMapIds = getZoneMapIds, getZoneMapIdAt = getZoneMapIdAt }

---Redraws as OpenMap's view pans or switches between its map and the game's.
local function hookOpenMap()
    local api = getApi()
    if isHooked or not api or type(api.RegisterCallback) ~= "function" then
        return
    end
    isHooked = true
    api.RegisterCallback(OWNER, "OpenMap_ViewChanged", function()
        ns.MapPins.handleViewMoved()
    end)
    api.RegisterCallback(OWNER, "OpenMap_StitchedChanged", function()
        ns.MapPins.queueRefresh()
    end)
end

---@return table? settings OpenMap's saved settings of its map (OpenMapDB.worldmap), nil before it has any
local function getSavedSettings()
    local saved = _G.OpenMapDB
    local settings = type(saved) == "table" and saved.worldmap
    return type(settings) == "table" and settings or nil
end

local OpenMap = {
    id = "OpenMap",
    label = "OpenMap",
    addon = "OpenMap",
    about = "Quest marks show on every zone in view on its joined-up map, not only the zone under it. Its own quest icons would double OneMoreQuest's: OneMoreQuest asks once whether to turn them off.",
    detect = function()
        return getApi() ~= nil
    end,
}

---@return boolean isShown OpenMap draws quest icons of its own: its "Quests from every zone" is on (as it starts),
---and the game's Quest Objectives filter, which its icons follow, is too
function OpenMap.areQuestIconsShown()
    local settings = getSavedSettings()
    if settings and settings.allQuests == false then
        return false
    end
    return not (GetCVar and GetCVar("questPOI") == "0")
end

function OpenMap.getStatus()
    return OpenMap.areQuestIconsShown() and ns.L("Its quest icons are on.") or ns.L("Its quest icons are off.")
end

---Asks, once, whether to turn OpenMap's own quest icons off: only while OneMoreQuest marks the log's quests itself.
function OpenMap.ask()
    if
        ns.settings.hasAnsweredOpenMap
        or not ns.settings.shouldShowMapPins
        or not ns.QuestState.areLogQuestsMarked() -- (left to the game's markers: OpenMap's icons go with those)
        or not getSavedSettings()
        or not OpenMap.areQuestIconsShown()
        or not StaticPopupDialogs
        or not StaticPopup_Show
    then
        return
    end
    StaticPopupDialogs[POPUP] = {
        text = ns.L(
            '%s: OpenMap draws an icon for every quest in your log on the zones around, so you would see tracked quests twice, and untracked ones vanish as you zoom in on them.\n\nTurn off OpenMap\'s "Quests from every zone"? Its other icons stay.',
            ns.ADDON_TITLE
        ),
        button1 = ns.L("Turn them off"),
        button2 = ns.L("Keep both"),
        OnAccept = function()
            ns.settings.hasAnsweredOpenMap = true
            local settings = getSavedSettings()
            if settings then
                settings.allQuests = false -- as its own switch writes it
            end
            ns.print(ns.L("OpenMap's quest icons are off; they leave the map as it is drawn again."))
        end,
        OnCancel = function(_, _, reason)
            -- Only the button is an answer; Escape or another popup pushing this one away asks again next time
            if reason == "clicked" then
                ns.settings.hasAnsweredOpenMap = true
            end
        end,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        preferredIndex = 3,
    }
    StaticPopup_Show(POPUP)
end

OpenMap.providers = {
    moments = {
        onLoginSettled = function()
            hookOpenMap()
            OpenMap.ask()
        end,
    },
    mapView = {
        getMapView = function(map)
            local api = getApi()
            if map ~= WorldMapFrame or not api or not api.IsStitched() then
                return nil
            end
            hookOpenMap() -- the map opened before the login settled
            return VIEW
        end,
    },
}
ns.Integrations.register(OpenMap)
