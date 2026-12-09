local _, ns = ...

-- The public API: how other addons work with OneMoreQuest. OneMoreQuestAPI.GetInterface(1) gives version 1:
--   registering an integration: an addon that gives OneMoreQuest what one of its open kinds takes (quest texts, a
--   narration, prices, drop rates, a waypoint arrow, nameplates, tracker lines, a quest history, group news, the
--   window's moments), its own or another addon's (a bridge);
--   reading the quest log as OneMoreQuest shows it (a quest, the tracked ones, the focus, a colour, what a creature
--   is wanted for, where a quest leads), and what a click could do (open a quest, focus it, show it on the map, put a
--   waypoint on it);
--   hearing of changes (the focus, the quests, the tracked ones, the integrations);
--   adding entries to OneMoreQuest's quest menus, by their tag, with the game's own Menu.ModifyMenu.
-- docs/API.md says it for the authors of those addons. Everything crossing here is checked and copied: another addon
-- never holds one of OneMoreQuest's own tables, and what it gives is taken only in the shape its kind reads (each
-- kind's outside rules, Integrations.lua). A version stays as released: an addition keeps it, a change that would
-- break a caller is a new version beside it.
--
-- OneMoreQuest's own integrations with other addons (Integrations\) register through it too, as another addon
-- would, so this file loads right after the registry. An addon that loads before OneMoreQuest puts its descriptor on
-- the list OneMoreQuestPending; it is registered at login.
local PublicAPI = {}
ns.PublicAPI = PublicAPI

local LIMITS = { id = 64, label = 48, about = 300, status = 200, places = 100 }
local MAX_LISTENER_ERRORS = 5 -- errors before a listener is no longer called
local EVENTS = { FOCUS_CHANGED = true, QUESTS_CHANGED = true, TRACKED_CHANGED = true, INTEGRATIONS_CHANGED = true }

local isCreated = false -- the login settled: a late integration is drawn at once
local listeners = {} -- [handle] = { event, callback, errors }
local nextHandle = 0
local queuedEvents = {} -- [event] = its arguments, told a frame later (never inside OneMoreQuest's own drawing)
local isTellingQueued = false
local lastLogSignature -- the quest log as last told (QUESTS_CHANGED only when it changed)
local lastWatchKey -- the tracked quests as last told (TRACKED_CHANGED)

-- Registering ---------------------------------------------------------------------------------------------------------

---@return table? copy An outside provider copied by its kind's rules: each function wrapped so its answers are
---cleaned, each value cleaned
---@return string? problem What it lacks that the kind requires
local function copyProvider(kindName, kind, given)
    local copy = {}
    for field, rule in pairs(kind.outside) do
        local value = given[field]
        if rule.answer and type(value) == "function" then
            local clean = rule.answer
            copy[field] = function(...)
                return clean(value(...))
            end
        elseif rule.value then
            copy[field] = rule.value(value)
        end
        if rule.isRequired and copy[field] == nil then
            return nil, string.format("its %s lacks %s", kindName, field)
        end
    end
    return copy
end

---@return table? providers Every provider of an outside descriptor copied, or nil
---@return string? problem Why it cannot be taken; with providers, the kinds this OneMoreQuest does not take, left out
---(an addon written for a newer one keeps what this one can use)
local function copyProviders(given)
    if type(given) ~= "table" then
        return nil, "it gives no providers"
    end
    local providers, skipped = {}, {}
    for kindName, provider in pairs(given) do
        local kind = type(kindName) == "string" and ns.Integrations.getKind(kindName)
        if not (kind and kind.outside) then
            skipped[#skipped + 1] = ns.Integrations.cleanText(tostring(kindName), 32) or "?"
        elseif type(provider) ~= "table" then
            return nil, string.format("its %s is not a table", kindName)
        else
            local copy, problem = copyProvider(kindName, kind, provider)
            if not copy then
                return nil, problem
            end
            providers[kindName] = copy
        end
    end
    table.sort(skipped)
    local note = #skipped > 0 and ("OneMoreQuest takes no " .. table.concat(skipped, ", ") .. " from other addons")
        or nil
    if next(providers) == nil then
        return nil, note or "it gives nothing"
    end
    return providers, note
end

---@return function? getStatus An outside getStatus whose answer is cleaned (asked guarded by the registry)
local function wrapStatus(getStatus)
    if type(getStatus) ~= "function" then
        return nil
    end
    return function()
        return ns.Integrations.cleanText(getStatus(), LIMITS.status)
    end
end

---@param isOwn boolean? Registered by OneMoreQuest's own files (its built-in integrations): only they may say so
---@return IntegrationDescriptor? descriptor An outside descriptor copied: only the fields an outside addon may set
---@return string? problem Why it cannot be taken; with a descriptor, a note on what was left out
local function copyDescriptor(given, isOwn)
    local cleanText = ns.Integrations.cleanText
    local id = cleanText(given.id, LIMITS.id)
    if not id then
        return nil, "an integration needs its id: your addon's folder name"
    end
    -- (by: the addon registering it; the id, for an addon registering itself under its folder name)
    local by = cleanText(given.by, LIMITS.id) or id
    if (by == ns.ADDON_FOLDER) ~= (isOwn == true) then
        return nil, id .. ": by names the addon registering it, and that is not OneMoreQuest"
    end
    local providers, problem = copyProviders(given.providers)
    if not providers then
        return nil, id .. ": " .. problem
    end
    local note = problem and (id .. ": " .. problem) or nil
    local descriptor = {
        id = id,
        by = by,
        label = cleanText(given.label, LIMITS.label) or id,
        about = cleanText(given.about, LIMITS.about),
        addon = cleanText(given.addon, LIMITS.id),
        isEnabledByDefault = given.isEnabledByDefault ~= false,
        detect = type(given.detect) == "function" and given.detect or nil, -- (asked guarded)
        getStatus = wrapStatus(given.getStatus),
        providers = providers,
    }
    for kindName, provider in pairs(providers) do
        local prepare = ns.Integrations.getKind(kindName).prepare
        if prepare then
            local problemOfKind = prepare(provider, descriptor)
            if problemOfKind then
                return nil, string.format("%s: its %s %s", id, kindName, problemOfKind)
            end
        end
    end
    return descriptor, note
end

local said = {} -- [text] = true once said in chat (an addon registering again each login is told once a session)
local results = {} -- [id] = { problem = why it was refused, note = what was left out }: GetIntegrationState's

---Says something about a registration in chat, once a session.
local function sayOnce(text)
    if not said[text] then
        said[text] = true
        ns.print(text)
    end
end

---Registers an outside addon's integration (or one of OneMoreQuest's own, isOwn). One that cannot be taken is
---refused; the reason is answered, and said once in chat.
---@return boolean isRegistered
---@return string? problem Why it was refused, or what of it was left out
local function register(given, isOwn)
    if type(given) ~= "table" then
        sayOnce("an integration is a table")
        return false, "an integration is a table"
    end
    -- (reading another addon's table may run its code: guarded)
    local isFine, descriptor, problem = pcall(copyDescriptor, given, isOwn)
    local id = type(given.id) == "string" and given.id or "?"
    if not isFine or not descriptor then
        problem = tostring(isFine and problem or descriptor)
        results[id] = { problem = problem }
        sayOnce(problem)
        return false, problem
    end
    local isRegistered, refusal = ns.Integrations.register(descriptor)
    if not isRegistered then
        results[id] = { problem = refusal }
        return false, refusal
    end
    results[descriptor.id] = { note = problem }
    if problem then
        sayOnce(problem)
    end
    if isCreated then
        ns.queueRefresh() -- (a late one: drawn at once)
    end
    return true, problem
end

function PublicAPI.registerIntegration(given)
    return register(given, false)
end

---@return table? state Where an integration stands, for its author: { state, errors, problem (why it was refused),
---note (what was left out) }; nil for an id never registered nor refused
function PublicAPI.getIntegrationState(id)
    local integration = type(id) == "string" and ns.Integrations.get(id)
    local result = results[id]
    if not integration and not result then
        return nil
    end
    return {
        state = integration and ns.Integrations.getState(integration) or "refused",
        errors = ns.Integrations.getErrorCount(id),
        problem = result and result.problem,
        note = result and result.note,
    }
end

---@return string[] kinds The kinds this OneMoreQuest takes from other addons, by name
function PublicAPI.getKinds()
    local names = {}
    for _, name in ipairs(ns.Integrations.getKindNames()) do
        if ns.Integrations.getKind(name).outside then
            names[#names + 1] = name
        end
    end
    table.sort(names)
    return names
end

-- Reading -------------------------------------------------------------------------------------------------------------

---@return table? quest A quest of the player's log as OneMoreQuest shows it, a copy; nil for one not in the log
function PublicAPI.getQuest(questId)
    if type(questId) ~= "number" or not ns.QuestState.isInLog(questId) then
        return nil
    end
    local quest = ns.QuestState.getQuest(questId)
    local objectives = {}
    for index, objective in ipairs(quest.objectives) do
        objectives[index] = {
            text = objective.shownText or objective.text,
            englishText = objective.text,
            kind = objective.type,
            have = objective.fulfilled,
            need = objective.required,
            isDone = objective.isFinished,
        }
    end
    return {
        questId = questId,
        title = quest.title,
        englishTitle = quest.englishTitle,
        level = quest.level,
        isComplete = quest.isComplete,
        objectives = objectives,
    }
end

---@return number[] questIds A copy of a list of quest ids
local function copyIds(questIds)
    local copy = {}
    for index, questId in ipairs(questIds) do
        copy[index] = questId
    end
    return copy
end

---@return number? r, number? g, number? b A tracked quest's colour on the map and the nameplates
function PublicAPI.getQuestColor(questId)
    if type(questId) ~= "number" or not ns.QuestState.isWatched(questId) then
        return nil
    end
    local color = ns.MapMarks.getQuestColor(nil, questId)
    return color[1], color[2], color[3]
end

---@return table[] wants What the quests of the log want of a creature, as its nameplate shows it, a copy: { kind
---("kill" or "loot"), questId, label, have, need, chance (0 to 1, where the spoiler choices tell it), isDone }; empty
---when no quest wants anything of it
function PublicAPI.getCreatureWants(npcId)
    local wants = {}
    if type(npcId) ~= "number" then
        return wants
    end
    for index, want in ipairs(ns.Nameplates.getWants(npcId) or {}) do
        wants[index] = {
            kind = want.kind,
            questId = want.questId,
            label = want.label,
            have = want.fulfilled,
            need = want.required,
            chance = want.chance,
            isDone = want.isDone,
        }
    end
    return wants
end

---@return table? entry A quest of the log as the tracker shows it (Model's, shared: to read); nil for another
local function getLogEntry(questId)
    if type(questId) ~= "number" or not ns.QuestState.isInLog(questId) then
        return nil
    end
    return ns.Model.composeEntry(questId, ns.Model.getPlayer())
end

---@return table[] places Where a quest of the log leads now, as the map marks it, a copy: { uiMapId, x, y (0 to 1),
---isTurnIn }; empty for a quest not in the log, or one whose places the spoiler choices hold back
function PublicAPI.getQuestPlaces(questId)
    local places = {}
    local entry = getLogEntry(questId)
    if not entry or not ns.Waypoints.isPlaceTold(entry) then
        return places
    end
    for _, place in ipairs(entry.places or {}) do
        local uiMapId = place.x >= 0 and ns.Database.getUiMapId(place.zoneId)
        if uiMapId and #places < LIMITS.places then
            places[#places + 1] = { uiMapId = uiMapId, x = place.x / 100, y = place.y / 100, isTurnIn = entry.isTurnIn }
        end
    end
    return places
end

-- Doing ---------------------------------------------------------------------------------------------------------------

---Opens a quest's page, as a click on it in the tracker does: in the quest window beside the map (alone in a fight, or where the player chose the quest log by itself),
---in the log when the player has it, else on the Available tab of where it starts.
---@return boolean isOpened
function PublicAPI.openQuest(questId)
    -- (a quest of the log, or one the quest database knows: no page for an id that is no quest)
    if type(questId) ~= "number" then
        return false
    end
    if not ns.QuestState.isInLog(questId) and ns.Database.getQuestField(questId, "name") == nil then
        return false
    end
    if InCombatLockdown and InCombatLockdown() and not (WorldMapFrame and WorldMapFrame:IsShown()) then
        return ns.Log.openAlone(questId) -- (the game opens no map for an addon in a fight)
    end
    ns.MapDock.open()
    ns.Log.showQuestAnywhere(questId)
    return true
end

---Puts a quest of the log in focus, as the player's click does; nil lets go of the focus.
---@return boolean isFocused
function PublicAPI.focusQuest(questId)
    if questId ~= nil and (type(questId) ~= "number" or not ns.QuestState.isInLog(questId)) then
        return false
    end
    ns.Focus.set(questId)
    return true
end

---Opens the map on where a quest of the log leads, as the tracker's click does (without opening its page). The game
---opens no map for an addon in a fight, and a place the spoiler choices hold back is not shown.
---@return boolean isShown
function PublicAPI.showQuestOnMap(questId)
    local entry = getLogEntry(questId)
    if not entry or not ns.Waypoints.isPlaceTold(entry) or entry.zoneId == ns.Location.UNKNOWN_ZONE_ID then
        return false
    end
    if InCombatLockdown and InCombatLockdown() and not (WorldMapFrame and WorldMapFrame:IsShown()) then
        return false
    end
    ns.MapDock.openMap()
    ns.MapDock.showQuest(entry)
    return WorldMapFrame ~= nil and WorldMapFrame:IsShown() == true
end

---Puts a waypoint on a quest of the log's nearest place, as the tracker's menu does: the arrow addon's (TomTom's)
---when one is in play, else the game's own.
---@return boolean isSet
function PublicAPI.setWaypoint(questId)
    local entry = getLogEntry(questId)
    return entry ~= nil and ns.Waypoints.setByHand(entry) == true
end

-- Quest menus ---------------------------------------------------------------------------------------------------------

-- The tag on every quest menu of OneMoreQuest's (a right click on a quest in the quest window or the tracker), for
-- other addons to add their entries with the game's Menu.ModifyMenu, as they do to the game's own quest menus. Not the
-- game's tags: addons that change those expect the game's own quest button as the menu's owner, and ours are pooled
-- rows. The quest is in the context data, a new table each time.
local QUEST_MENU_TAG = "MENU_ONEMOREQUEST_QUEST"

---Tags a quest menu as it is described, so other addons' Menu.ModifyMenu callbacks run on it with
---{ questID = questId }. OneMoreQuest's own menus with the gamepad interface run no such callbacks (and ignore it).
---@param root table The menu's root description (the generator's second argument)
---@param questId number
function PublicAPI.tagQuestMenu(root, questId)
    if type(root.SetTag) == "function" then
        root:SetTag(QUEST_MENU_TAG, { questID = questId })
    end
end

-- Hearing -------------------------------------------------------------------------------------------------------------

---Calls one listener, guarded: its error is reported (whatever it threw: nil, a table), and after
---MAX_LISTENER_ERRORS it is no longer called.
local telling -- the listener being called now, for its error handler

---A listener's error handler: reported while its code is still on the stack (BugSack shows the traceback), saying
---whose it is when the caller gave its name to GetInterface.
local function reportListenerError(problem)
    if geterrorhandler and telling then
        local whose = telling.caller and (telling.caller .. ", a listener of ") or "a listener of "
        geterrorhandler()(string.format("%s (%s%s): %s", ns.ADDON_TITLE, whose, telling.event, tostring(problem)))
    end
    return problem
end

local function tellListener(handle, listener, arguments)
    local previous = telling
    telling = listener
    local isFine = xpcall(listener.callback, reportListenerError, unpack(arguments, 1, arguments.n))
    telling = previous
    if isFine then
        return
    end
    listener.errors = listener.errors + 1
    if listener.errors >= MAX_LISTENER_ERRORS then
        listeners[handle] = nil
    end
end

---Tells every listener of each event queued. The listeners are taken first, in the order they came: one added by a
---callback hears the next telling, one taken away by a callback is not told.
local function tellQueued()
    isTellingQueued = false
    local told = queuedEvents
    queuedEvents = {}
    local handles = {}
    for handle in pairs(listeners) do
        handles[#handles + 1] = handle
    end
    table.sort(handles)
    for _, handle in ipairs(handles) do
        local listener = listeners[handle]
        local arguments = listener and told[listener.event]
        if arguments then
            tellListener(handle, listener, arguments)
        end
    end
end

---Queues an event for its listeners, told a frame later: one telling for a burst of the same event.
local function queueEvent(event, ...)
    if not next(listeners) then
        return
    end
    queuedEvents[event] = { n = select("#", ...), ... }
    if not isTellingQueued then
        isTellingQueued = true
        C_Timer.After(0, tellQueued)
    end
end

---The quest log and the tracked quests as they are now: what QUESTS_CHANGED and TRACKED_CHANGED are told against (a
---first listener hears of a change, not of the log it found)
local function rememberLog()
    if ns.isLoggedIn then
        lastLogSignature, lastWatchKey = ns.QuestState.getLogSignature(), ns.QuestState.getWatchKey()
    end
end

---@return number handle For Off. An event OneMoreQuest does not tell, or a callback that is not a function, is the
---caller's mistake: an error at its line.
---@param caller string? The name the caller gave GetInterface: said with its listener's errors
---@param level number? The error's level: the caller's line (2 when called directly)
function PublicAPI.on(event, callback, caller, level)
    level = level or 2
    if not EVENTS[event] then
        local known = {}
        for name in pairs(EVENTS) do
            known[#known + 1] = name
        end
        table.sort(known)
        error(string.format("OneMoreQuest tells no event %s (%s)", tostring(event), table.concat(known, ", ")), level)
    end
    if type(callback) ~= "function" then
        error("OneMoreQuest's On takes the event and a function", level)
    end
    if next(listeners) == nil then
        rememberLog()
    end
    nextHandle = nextHandle + 1
    listeners[nextHandle] = { event = event, callback = callback, errors = 0, caller = caller }
    return nextHandle
end

function PublicAPI.off(handle)
    if handle ~= nil then
        listeners[handle] = nil
    end
end

ns.on("FOCUS_CHANGED", function(questId)
    queueEvent("FOCUS_CHANGED", questId)
end)
ns.on("INTEGRATIONS_CHANGED", function()
    queueEvent("INTEGRATIONS_CHANGED")
end)

---After a redraw: the quests changed when the log's signature did, the tracked ones when the tracked list did (only
---worked out while someone listens).
local function noticeChanges()
    if not next(listeners) then
        return
    end
    local signature = ns.QuestState.getLogSignature()
    if signature ~= lastLogSignature then
        lastLogSignature = signature
        queueEvent("QUESTS_CHANGED")
    end
    local watchKey = ns.QuestState.getWatchKey()
    if watchKey ~= lastWatchKey then
        lastWatchKey = watchKey
        queueEvent("TRACKED_CHANGED")
    end
end

-- The interface ---------------------------------------------------------------------------------------------------------

local VERSION_1 = {
    RegisterIntegration = PublicAPI.registerIntegration,
    GetVersion = function()
        return ns.getAddOnVersion(ns.ADDON_FOLDER or "OneMoreQuest")
    end,
    GetQuest = PublicAPI.getQuest,
    GetLogQuests = function()
        return copyIds(ns.QuestState.getLogQuestIds())
    end,
    GetTrackedQuests = function()
        return copyIds(ns.QuestState.getWatchedQuestIds())
    end,
    GetFocusedQuest = function()
        return ns.Focus.get()
    end,
    GetQuestColor = PublicAPI.getQuestColor,
    GetCreatureWants = PublicAPI.getCreatureWants,
    GetQuestPlaces = PublicAPI.getQuestPlaces,
    OpenQuest = PublicAPI.openQuest,
    FocusQuest = PublicAPI.focusQuest,
    ShowQuestOnMap = PublicAPI.showQuestOnMap,
    SetWaypoint = PublicAPI.setWaypoint,
    On = PublicAPI.on,
    Off = PublicAPI.off,
    GetIntegrationState = PublicAPI.getIntegrationState,
    GetKinds = PublicAPI.getKinds,
    -- What an integration gives changed (its prices after a scan, its drop rates): worked out again, a frame later
    NotifyChanged = function()
        ns.Integrations.queueChange()
    end,
}

---@param interface table
---@param fn function
---@param name string
---@return function guarded The function, refusing to be called with a colon (OMQ:GetQuest(id) would read the
---interface itself as the quest id, and answer nothing): an error at the caller's line saying so
local function refuseColon(interface, fn, name)
    return function(first, ...)
        if first == interface then
            error(string.format("OneMoreQuest: call OMQ.%s(...) with a dot, not a colon", name), 2)
        end
        return fn(first, ...)
    end
end

---@param isOwn boolean? OneMoreQuest's own files' (its built-in integrations): RegisterIntegration takes by =
---OneMoreQuest
---@param caller string? The calling addon's name: said with its listeners' errors, and its integrations' by when they
---give none
---@return table interface Version 1's functions in a table of the caller's own (what one addon does to it touches no
---other)
local function makeInterface(isOwn, caller)
    local interface = {}
    local functions = {}
    for name, fn in pairs(VERSION_1) do
        functions[name] = fn
    end
    functions.RegisterIntegration = function(given)
        if type(given) == "table" and given.by == nil and caller and not isOwn then
            -- (a copy, so the caller's own table is left as it gave it)
            local withBy = {}
            for key, value in pairs(given) do
                withBy[key] = value
            end
            withBy.by = caller
            given = withBy
        end
        return register(given, isOwn)
    end
    functions.On = function(event, callback)
        -- (not a tail call: the error's level counts this frame)
        local handle = PublicAPI.on(event, callback, caller, 3)
        return handle
    end
    for name, fn in pairs(functions) do
        interface[name] = refuseColon(interface, fn, name)
    end
    return interface
end

---@return table interface The API as OneMoreQuest's own integrations (Integrations\) use it: the same as another
---addon's, except that they may say they are built in
function PublicAPI.getOwnInterface()
    return makeInterface(true, ns.ADDON_FOLDER)
end

-- The only global besides the saved variables and the frames the game needs by name: what other addons call
OneMoreQuestAPI = {
    ---@param version number The version asked for: 1
    ---@param caller string? The calling addon's name (its folder name), as Auctionator's callerID: said with its
    ---listeners' errors, and its integrations' by when they give none
    ---@return table? interface The functions of that version of the API, the caller's own table; nil for a version
    ---this OneMoreQuest lacks
    GetInterface = function(version, caller)
        if caller ~= nil and (type(caller) ~= "string" or caller == "") then
            error("OneMoreQuest: GetInterface(1, name): the name is your addon's folder name", 2)
        end
        if version ~= 1 then
            return nil
        end
        return makeInterface(false, caller)
    end,
}

---A waiting function's error handler: reported while its code is still on the stack.
local function reportPendingError(problem)
    if geterrorhandler then
        geterrorhandler()(string.format("%s (OneMoreQuestPending): %s", ns.ADDON_TITLE, tostring(problem)))
    end
    return problem
end

---Takes what waits on the list OneMoreQuestPending: an addon that loaded before OneMoreQuest (or before it was ready)
---puts there a descriptor to register, or a function to call with the interface (to register and listen alike).
---Read at login and again whenever another addon loads after it; the list stays, emptied, for those still to come.
local function takePending()
    local pending = OneMoreQuestPending
    if type(pending) ~= "table" then
        OneMoreQuestPending = {}
        return
    end
    -- (taken out first: an entry that adds another leaves it for the next reading, in a list without holes)
    local taken = {}
    for index, entry in ipairs(pending) do
        taken[index] = entry
    end
    for index = #pending, 1, -1 do
        pending[index] = nil
    end
    for _, entry in ipairs(taken) do
        if type(entry) == "function" then
            xpcall(entry, reportPendingError, makeInterface(false))
        else
            PublicAPI.registerIntegration(entry)
        end
    end
end

---At login, once every addon has loaded: those that came before OneMoreQuest loaded are registered (this file loads
---before the kinds' modules, so not earlier), ahead of every module's start.
local function registerPending()
    takePending()
    isCreated = true
end

-- (an addon loaded after login, on demand, may have put its integration on the list as it loaded)
ns.on("OTHER_ADDON_LOADED", takePending)

ns.registerModule({ name = "PublicAPI", create = registerPending, refresh = noticeChanges })
