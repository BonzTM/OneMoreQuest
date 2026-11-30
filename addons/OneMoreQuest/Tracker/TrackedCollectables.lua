local _, ns = ...

-- What the player tracks from the collections (an appearance or a mount: "Track" in its journal), in the tracker
-- under the quests, as the game's own tracker shows it in its Adventure section: each a section titled by its name,
-- where it comes from (a creature that drops it, a vendor, a recipe), and for one with a place, whether the way is
-- known, or the next step of it while it is the waypoint. Collected, an appearance stops being tracked, as the game's
-- tracker does. It is OneMoreQuest's own source of the kind "tracker" (TrackerSections), drawn as another addon's
-- sections are, asked again only when the game says the tracked things changed.
local TrackedCollectables = {}
ns.TrackedCollectables = TrackedCollectables

-- The targets with a place in the world to go to: a vendor's, a boss's (the game's own list)
local NAVIGABLE_TARGETS = { Vendor = true, JournalEncounter = true }

local onChange -- tells the tracker the tracked things changed: given when the source is started

---@return boolean isEnabled The game has collections tracking, and it is switched on (Forever's realms have it)
local function isEnabled()
    if not (type(C_ContentTracking) == "table" and C_ContentTracking.GetCollectableSourceTypes and Enum) then
        return false
    end
    local isFine, enabled = pcall(C_ContentTracking.GetCollectableSourceTrackingEnabled)
    return isFine and enabled == true
end

---Calls back with each tracked thing: its type (Enum.ContentTrackingType) and id, in the game's order.
local function forEachTracked(callback)
    if not isEnabled() then
        return
    end
    for _, trackableType in ipairs(C_ContentTracking.GetCollectableSourceTypes() or {}) do
        for _, trackableId in ipairs(C_ContentTracking.GetTrackedIDs(trackableType) or {}) do
            callback(trackableType, trackableId)
        end
    end
end

---@return boolean hasAny Something is tracked
local function hasTracked()
    local hasAny = false
    forEachTracked(function()
        hasAny = true
    end)
    return hasAny
end

---@return boolean isTarget The target is of one of the types named (Enum.ContentTrackingTargetType's names)
local function isTargetOf(targetType, names)
    for name in pairs(names) do
        if Enum.ContentTrackingTargetType and targetType == Enum.ContentTrackingTargetType[name] then
            return true
        end
    end
    return false
end

---@return string? text Where a target with a place stands: no place known, no way there, or the way's next step
---while it is the waypoint (nil when there is nothing to say yet)
local function readWayLine(trackableType, trackableId)
    local Result = Enum.ContentTrackingResult or {}
    local ignoreWaypoint = true
    local result, mapId = C_ContentTracking.GetBestMapForTrackable(trackableType, trackableId, ignoreWaypoint)
    if result == Result.DataPending then
        return nil
    end
    if result ~= Result.Success or not mapId then
        return ns.L("Location unavailable")
    end
    local navigable, isNavigable = C_ContentTracking.IsNavigable(trackableType, trackableId)
    if navigable == Result.Failure or (navigable == Result.Success and not isNavigable) then
        return ns.L("Route unavailable")
    end
    local superType, superId = C_SuperTrack.GetSuperTrackedContent()
    if superType == trackableType and superId == trackableId then
        return C_ContentTracking.GetWaypointText(trackableType, trackableId)
    end
    return nil
end

---@return table? section A tracked thing's section: its name, where it comes from; nil while the game has no target
local function readTracked(trackableType, trackableId)
    local targetType, targetId = C_ContentTracking.GetCurrentTrackingTarget(trackableType, trackableId)
    if not targetType then
        return nil
    end
    local objective = C_ContentTracking.GetObjectiveText(targetType, targetId)
    local lines = { { id = 1, text = objective or ns.L("Retrieving information") } }
    if objective and isTargetOf(targetType, NAVIGABLE_TARGETS) then
        local wayText = readWayLine(trackableType, trackableId)
        lines[2] = wayText and { id = 2, text = wayText } or nil
    end
    return {
        id = trackableType .. ":" .. trackableId,
        title = C_ContentTracking.GetTitle(trackableType, trackableId),
        lines = lines,
    }
end

---@return TrackerSection[] sections Every tracked thing, in the game's order, checked as another addon's are
function TrackedCollectables.getSections()
    local sections = {}
    forEachTracked(function(trackableType, trackableId)
        -- (one the game answers oddly for stops no other)
        local isFine, section = pcall(readTracked, trackableType, trackableId)
        if isFine and section then
            sections[#sections + 1] = section
        end
    end)
    return ns.TrackerSections.cleanSections(sections)
end

-- Clicks, as on the game's tracker ----------------------------------------------------------------------------------

local function untrack(trackableType, trackableId)
    C_ContentTracking.StopTracking(trackableType, trackableId, Enum.ContentTrackingStopType.Manual)
end

---A plain click: the achievement or recipe it comes from, else the map where it is.
local function openTarget(trackableType, trackableId)
    local targetType, targetId = C_ContentTracking.GetCurrentTrackingTarget(trackableType, trackableId)
    if isTargetOf(targetType, { Achievement = true }) and ShowAchievementFrameForAchievement then
        ShowAchievementFrameForAchievement(targetId)
    elseif isTargetOf(targetType, { Profession = true }) and ProfessionsUtil then
        ProfessionsUtil.OpenProfessionFrameToRecipe(targetId)
    elseif ContentTrackingUtil then
        ContentTrackingUtil.OpenMapToTrackable(trackableType, trackableId)
    end
end

---The right click's menu: open it in the collections (an appearance), make it the waypoint (one with a place),
---stop tracking it.
local function openMenu(trackableType, trackableId)
    local isAppearance = trackableType == Enum.ContentTrackingType.Appearance
    local targetType = C_ContentTracking.GetCurrentTrackingTarget(trackableType, trackableId)
    ns.openMenu(ns.TrackerSections.getMenuOwner(), function(_, root)
        ns.Widgets.setMenuFonts(root) -- Czech letters in the game's menu
        root:CreateTitle(C_ContentTracking.GetTitle(trackableType, trackableId) or "")
        if isTargetOf(targetType, NAVIGABLE_TARGETS) then
            ns.Widgets.setMenuIcon(
                root:CreateButton(ns.L("Set a waypoint"), function()
                    C_SuperTrack.SetSuperTrackedContent(trackableType, trackableId)
                end),
                "waypoint"
            )
        end
        if isAppearance and TransmogUtil then
            ns.Widgets.setMenuIcon(
                root:CreateButton(ns.L("Open in the collections"), function()
                    TransmogUtil.OpenCollectionToItem(trackableId)
                end),
                "questLog"
            )
        end
        ns.Widgets.setMenuIcon(
            root:CreateButton(ns.L("Untrack"), function()
                untrack(trackableType, trackableId)
            end),
            "untrack"
        )
    end)
end

---A click on a tracked thing's line, or a right click on its heading: a plain click opens where it comes from,
---shift-click stops tracking it, ctrl-click tries an appearance on, a right click offers its actions.
function TrackedCollectables.click(sectionId, _, mouseButton)
    local trackableType, trackableId = tostring(sectionId):match("^(%d+):(%d+)$")
    trackableType, trackableId = tonumber(trackableType), tonumber(trackableId)
    if not trackableId then
        return
    end
    if mouseButton == "RightButton" then
        openMenu(trackableType, trackableId)
    elseif ContentTrackingUtil and ContentTrackingUtil.ProcessChatLink(trackableType, trackableId) then
        return -- (the game says such things cannot be linked yet)
    elseif IsShiftKeyDown() then
        untrack(trackableType, trackableId)
    elseif trackableType == Enum.ContentTrackingType.Appearance and IsModifiedClick("DRESSUP") then
        DressUpVisual(trackableId)
    else
        openTarget(trackableType, trackableId)
    end
end

-- Keeping it current --------------------------------------------------------------------------------------------------

local function handleChange()
    if onChange and hasTracked() then
        onChange()
    end
end

---An appearance collected stops being tracked, as the game's tracker does (hidden, it does not).
local function handleAppearanceCollected(sourceId)
    local Appearance = Enum and Enum.ContentTrackingType and Enum.ContentTrackingType.Appearance
    if isEnabled() and Appearance and C_ContentTracking.IsTracking(Appearance, sourceId) then
        C_ContentTracking.StopTracking(Appearance, sourceId, Enum.ContentTrackingStopType.Collected)
    end
end

ns.Integrations.register({
    id = "OneMoreQuest:TrackedCollectables",
    label = "Tracked collectables",
    isInternal = true, -- (the game's own feature: not listed with the addons OneMoreQuest works with)
    providers = {
        tracker = {
            group = "Collections", -- (under its heading, as on the game's tracker)
            start = function(notify)
                onChange = notify
            end,
            getSections = TrackedCollectables.getSections,
            onClick = TrackedCollectables.click,
        },
    },
})

ns.registerModule({
    name = "TrackedCollectables",
    events = {
        -- (tracked or no longer: told even when it was the last one)
        CONTENT_TRACKING_UPDATE = function()
            if onChange then
                onChange()
            end
        end,
        TRANSMOG_COLLECTION_SOURCE_ADDED = handleAppearanceCollected,
        SUPER_TRACKING_CHANGED = handleChange,
        TRACKING_TARGET_INFO_UPDATE = handleChange,
        TRACKABLE_INFO_UPDATE = handleChange,
    },
})
