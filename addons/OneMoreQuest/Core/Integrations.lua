local _, ns = ...

-- Every other addon OneMoreQuest works with is an integration, registered here: OneMoreQuest's own (one file each
-- under Integrations\), and addons that register themselves or bridge another addon to OneMoreQuest through the
-- public API (PublicAPI.lua, which checks and copies what they give first). An integration names the addon it works
-- with and brings providers, one for each kind it gives. When an addon registers itself, OneMoreQuest's own
-- integration with it stands aside.
--
-- A kind is a slot OneMoreQuest reads from: quest texts, quest data, prices, waypoints... The module that reads it
-- defines it (defineKind): what a provider of it must have, and how several combine (its policy):
--   "chain"   asked in order, the first real answer wins (quest data, prices)
--   "pick"    one at a time, the first in order (a waypoint arrow)
--   "merge"   every one answers, combined by the module in order (history, party sync)
--   "notify"  every one is told of a moment (the map docked, the login settled)
-- The registry keeps which integrations are in play: switched on (the player's choice over the integration's own
-- default), its addon loaded, and its own detect saying yes. Every call into a provider goes through call(): guarded,
-- and an integration that keeps failing is taken out of play for the session.
local Integrations = {}
ns.Integrations = Integrations

local MAX_ERRORS = 5 -- errors in a session before an integration is stopped

---@class IntegrationDescriptor
---@field id string Unique: the addon's folder name, or "Bridge:Target"
---@field label string As players know it
---@field about string What it brings, in English (translated where shown)
---@field addon string? The addon whose features it uses: it applies only while that addon is loaded
---@field by string? The addon that registered it through the public API (nil: OneMoreQuest itself)
---@field isEnabledByDefault boolean? false: off until the player switches it on (default on)
---@field isRequired boolean? OneMoreQuest cannot work without it (QuestieDB): listed, never switched off
---@field isInternal boolean? OneMoreQuest's own source (what it learned by playing): not listed with the addons
---@field detect (fun(): boolean)? Whether it applies now, beyond its addon being loaded
---@field getStatus (fun(): string?)? Something the player should know now, shown with it
---@field providers table<string, table> One provider for each kind it gives

---@class IntegrationKind
---@field policy "chain"|"pick"|"merge"|"notify"
---@field label string? What it gives, as the settings name it ("Prices"), in English (translated where shown)
---@field isOrderFixed boolean? Its providers' own order holds; the player does not choose which is first (quest data:
---QuestieDB's dungeons first, the others joined to them)
---@field required string[]? The functions a provider of the kind must have
---@field onChange fun()? Called when the kind's providers in play change (one came, went, or was switched)
---@field outside table<string, { answer: fun(...): any }|{ value: fun(value: any): any }>? What another addon may
---give for the kind through the public API (PublicAPI.lua), and how it is checked: each function's answers pass
---through its answer cleaner, each value through its value cleaner. A kind without it takes nothing from outside.
---@field prepare fun(provider: table, descriptor: IntegrationDescriptor)? Joins an outside provider to what the kind's
---module expects of one, once copied (a narration to its quest texts)
---@field describe (fun(provider: table): string?)? What the player should know of a provider in play, in their
---language (a translation for another language: used only while OneMoreQuest speaks it)
---@field isShared (fun(provider: table): boolean)? Whether a provider in play competes with the others now (the
---settings' "asked first"): one for another language never does

local integrations = {} ---@type IntegrationDescriptor[] In the order registered
local byId = {} ---@type table<string, IntegrationDescriptor>
local kinds = {} ---@type table<string, IntegrationKind>
local errorCounts = {} -- [id] = errors this session
local stopped = {} -- [id] = true once stopped after errors
local integrationOfProvider = {} -- [provider] = its integration
local refused = {} -- [id] = true once a bad descriptor was reported (once a session)
local replacedBy = {} -- [id of one of OneMoreQuest's own] = id of the addon's own registration, which it stands aside for
local detectReported = {} -- [id] = true once its detect's error was reported
-- The providers of each kind in play when last worked out, to notice a change no switch made (an addon loaded late,
-- a detect saying yes at last); and whether a handleChange is on its way for it
local previousByKind, isChangeQueued = {}, false
-- The providers of each kind in play, worked out once a frame (ns.frameNumber): asked tens of thousands of times as
-- quest lists are worked out
local activeByKind, activeFrame = {}, nil

---Defines a kind: its policy and what its providers must have. Called by the module that reads it, as it loads.
---@param name string
---@param kind IntegrationKind
function Integrations.defineKind(name, kind)
    kinds[name] = kind
end

---@return IntegrationKind? kind A kind as its module defined it
function Integrations.getKind(name)
    return kinds[name]
end

---@return string[] names Every kind defined, in no order
function Integrations.getKindNames()
    local names = {}
    for name in pairs(kinds) do
        names[#names + 1] = name
    end
    return names
end

---Something an outside addon gave changed (its prices after a scan, its lines): what was worked out from it is
---worked out again, a frame later, once however often it is asked.
function Integrations.queueChange()
    if not isChangeQueued then
        isChangeQueued = true
        if C_Timer and C_Timer.After then
            C_Timer.After(0, function()
                isChangeQueued = false
                Integrations.handleChange()
            end)
        else
            isChangeQueued = false
            Integrations.handleChange()
        end
    end
end

---@return string? text A string from another addon made plain (a "|" escape code cannot slip a texture or a link in)
---and cut to a length in bytes, never inside a letter (a Czech "ř" is two); nil for anything else or an empty one
function Integrations.cleanText(value, maxLength)
    if type(value) ~= "string" or value == "" then
        return nil
    end
    local cut = value:sub(1, maxLength)
    if #value > maxLength then
        -- (back off a letter cut in two: the bytes after its first one are 0x80 to 0xBF)
        local nextByte = value:byte(maxLength + 1)
        local length = maxLength
        while nextByte and nextByte >= 0x80 and nextByte <= 0xBF and length > 0 do
            nextByte = value:byte(length)
            length = length - 1
        end
        cut = value:sub(1, length)
    end
    return (cut:gsub("|", "||"))
end

-- The cleaners a kind's outside rules use: what another addon answers is taken only in the shape asked for
Integrations.Clean = {
    ---Answers nothing (a function called for what it does: play, stop)
    nothing = function()
        return nil
    end,
    ---Answers what it answers, untouched (a handle given back only to the same addon)
    anything = function(...)
        return ...
    end,
    ---Answers true or false: anything but nil and false is a yes, as Lua reads it (an addon's `return MyAddonDB`)
    flag = function(value)
        return value ~= nil and value ~= false
    end,
    ---Answers a price in copper: a whole number, not below zero; nil for anything else
    copper = function(value)
        if type(value) == "number" and value >= 0 and value < 1e12 then
            return math.floor(value)
        end
        return nil
    end,
    ---@return fun(value: any): string? clean A text cut to that length
    text = function(maxLength)
        return function(value)
            return Integrations.cleanText(value, maxLength)
        end
    end,
}

---@return boolean isBuiltIn It ships with OneMoreQuest: registered by OneMoreQuest itself, through the registry or
---through the public API as another addon would
function Integrations.isBuiltIn(integration)
    return integration.by == nil or integration.by == ns.ADDON_FOLDER
end

---An addon that registers itself through the public API takes over from OneMoreQuest's own integration with it:
---the built-in one (whose addon is the one registering) stands aside.
local function noteReplacement(descriptor)
    local isNewBuiltIn = Integrations.isBuiltIn(descriptor)
    for _, integration in ipairs(integrations) do
        local isBuiltIn = Integrations.isBuiltIn(integration)
        if not isNewBuiltIn and isBuiltIn and integration.addon == descriptor.by then
            replacedBy[integration.id] = descriptor.id
        elseif isNewBuiltIn and not isBuiltIn and descriptor.addon == integration.by then
            replacedBy[descriptor.id] = integration.id
        end
    end
end

---An addon registering itself under the id OneMoreQuest's own integration with it has (its folder name, as the guide
---says): the built-in moves to an id of its own and stands aside (noteReplacement); the player's switch for that id
---now belongs to the addon's own. A built-in coming after the addon's own takes an id of its own the same way.
local function makeRoom(descriptor)
    local holder = type(descriptor) == "table" and type(descriptor.id) == "string" and byId[descriptor.id]
    if not holder then
        return
    end
    local isNewBuiltIn, isHolderBuiltIn = Integrations.isBuiltIn(descriptor), Integrations.isBuiltIn(holder)
    if isHolderBuiltIn and not isNewBuiltIn and descriptor.by == holder.addon then
        byId[holder.id] = nil
        holder.id = ns.ADDON_FOLDER .. ":" .. holder.id
        byId[holder.id] = holder
    elseif isNewBuiltIn and not isHolderBuiltIn and holder.by == descriptor.addon then
        descriptor.id = ns.ADDON_FOLDER .. ":" .. descriptor.id
    end
end

---@return string? problem Why a descriptor cannot be taken, nil when it can
local function findProblem(descriptor)
    if type(descriptor) ~= "table" or type(descriptor.id) ~= "string" or descriptor.id == "" then
        return "an integration needs an id"
    end
    if byId[descriptor.id] then
        return descriptor.id .. " is registered already"
    end
    if type(descriptor.label) ~= "string" or type(descriptor.providers) ~= "table" then
        return descriptor.id .. " needs a label and its providers"
    end
    for kindName, provider in pairs(descriptor.providers) do
        local kind = kinds[kindName]
        if kind and type(provider) == "table" then
            for _, functionName in ipairs(kind.required or {}) do
                if type(provider[functionName]) ~= "function" then
                    return string.format("%s's %s lacks %s", descriptor.id, kindName, functionName)
                end
            end
        elseif kind then
            return string.format("%s's %s is not a table", descriptor.id, kindName)
        end
    end
    return nil
end

---Registers an integration. One that cannot be taken is refused, said once in chat.
---@param descriptor IntegrationDescriptor
---@return boolean isRegistered
---@return string? problem Why it was refused
function Integrations.register(descriptor)
    makeRoom(descriptor)
    local problem = findProblem(descriptor)
    if problem then
        local id = type(descriptor) == "table" and tostring(descriptor.id) or "?"
        if not refused[id] then
            refused[id] = true
            ns.print(problem)
        end
        return false, problem
    end
    noteReplacement(descriptor)
    integrations[#integrations + 1] = descriptor
    byId[descriptor.id] = descriptor
    for _, provider in pairs(descriptor.providers) do
        integrationOfProvider[provider] = descriptor
    end
    Integrations.handleChange()
    return true
end

---@return IntegrationDescriptor? integration The integration of that id
function Integrations.get(id)
    return byId[id]
end

---@return IntegrationDescriptor[] integrations Every one registered, in the order registered (to read)
function Integrations.getAll()
    return integrations
end

---@return boolean isOn The player has it switched on, or left it at its own default (one OneMoreQuest cannot do
---without, QuestieDB, is always on)
function Integrations.isEnabled(integration)
    if integration.isRequired then
        return true
    end
    local saved = ns.settings.integrations and ns.settings.integrations[integration.id]
    if type(saved) == "table" and saved.isOn ~= nil then
        return saved.isOn == true
    end
    return integration.isEnabledByDefault ~= false
end

---Switches an integration on or off, as the player chose (kept with the settings). Switched on, one stopped after
---errors gets another chance.
function Integrations.setEnabled(id, isOn)
    ns.settings.integrations = type(ns.settings.integrations) == "table" and ns.settings.integrations or {}
    local integration = byId[id]
    local isDefault = integration and (integration.isEnabledByDefault ~= false) == isOn
    ns.settings.integrations[id] = not isDefault and { isOn = isOn } or nil
    if isOn then
        stopped[id], errorCounts[id] = nil, nil
    end
    Integrations.handleChange()
end

local detecting -- the integration whose detect runs now, for its error handler

---A detect's error handler: reported with its stack, once a session (a detect is asked every frame).
local function reportDetectError(problem)
    local id = detecting and detecting.id or "?"
    if not detectReported[id] and geterrorhandler then
        detectReported[id] = true
        geterrorhandler()(string.format("%s (%s detect): %s", ns.ADDON_TITLE, id, tostring(problem)))
    end
    return problem
end

---@return boolean isDetected It applies now: its own detect says so; without one, its addon is loaded (an addon's
---folder name is not always known for sure, so a detect that looks for the addon's own tables wins)
local function isDetected(integration)
    if integration.detect then
        local previous = detecting
        detecting = integration
        local isFine, isApplying = xpcall(integration.detect, reportDetectError)
        detecting = previous
        return isFine and isApplying ~= nil and isApplying ~= false
    end
    return integration.addon == nil or ns.isAddOnLoaded(integration.addon)
end

---@return boolean isAbsent Its addon is not enabled in the game (not loaded), and its own detect does not find it
---either: it is not in play, whatever its switch says, and comes into play by itself once the addon is enabled
local function isAbsent(integration)
    if integration.addon == nil or ns.isAddOnLoaded(integration.addon) then
        return false
    end
    return not (integration.detect and isDetected(integration))
end

---@return boolean isReplaced One of OneMoreQuest's own that stands aside: its addon registered itself, and that one
---is in play (switched off, stopped or waiting, the built-in carries on rather than leave nothing)
local function isReplaced(integration)
    local own = byId[replacedBy[integration.id] or ""]
    return own ~= nil and Integrations.getState(own) == "active"
end

---@return "active"|"off"|"stopped"|"waiting"|"absent"|"replaced" state Where an integration stands: in play; switched
---off by the player; stopped after errors; waiting for its addon to be ready (loaded, but its detect not yet saying
---so); its addon not enabled in the game; or standing aside for the addon's own registration
function Integrations.getState(integration)
    if isReplaced(integration) then
        return "replaced"
    elseif isAbsent(integration) then
        return "absent"
    elseif not Integrations.isEnabled(integration) then
        return "off"
    elseif stopped[integration.id] then
        return "stopped"
    elseif not isDetected(integration) then
        return "waiting"
    end
    return "active"
end

-- Worked out once a frame for each kind asked: what it needs is kept, not built anew each time
local rankByKind = {} -- [kind] = the player's order as { [id] = position }, until it changes (handleChange)
local sortPosition = {} -- [provider] = where it sorts (one table, reused)
local function comparePositions(first, second)
    return sortPosition[first] < sortPosition[second]
end

---@return table<string, number> rankById The player's order for a kind: position by integration id
local function getRank(kindName)
    local rank = rankByKind[kindName]
    if not rank then
        local order = ns.settings.integrationOrder and ns.settings.integrationOrder[kindName]
        rank = {}
        for index, id in ipairs(type(order) == "table" and order or {}) do
            rank[id] = index
        end
        rankByKind[kindName] = rank
    end
    return rank
end

---@param isEveryPick boolean? For a "pick" kind, every one in play in order, not the first alone (the settings' order)
---@return table[] providers A kind's providers in play, in order: the player's order, then the providers' own
---(their order field), then as registered. For a "pick" kind, the first alone.
local function workOutActive(kindName, isEveryPick)
    local found, rank = {}, getRank(kindName)
    for index, integration in ipairs(integrations) do
        local provider = integration.providers[kindName]
        if provider and Integrations.getState(integration) == "active" then
            found[#found + 1] = provider
            sortPosition[provider] = (rank[integration.id] or 1000) * 100000 + (provider.order or 500) * 100 + index
        end
    end
    if #found > 1 then
        table.sort(found, comparePositions)
    end
    local kind = kinds[kindName]
    if kind and kind.policy == "pick" and #found > 1 and not isEveryPick then
        return { found[1] }
    end
    return found
end

---A kind's providers in play differ from the last time they were worked out, though nothing switched them (an
---addon loaded late, a detect saying yes at last): every kind is told, as for a switch, a frame later (not from
---inside the asking).
local function noticeChange(kindName, active)
    local previous = previousByKind[kindName]
    previousByKind[kindName] = active
    if not previous or isChangeQueued then
        return
    end
    local isSame = #previous == #active
    for index = 1, #active do
        if previous[index] ~= active[index] then
            isSame = false
            break
        end
    end
    if not isSame then
        Integrations.queueChange()
    end
end

---@return table[] providers A kind's providers in play now, in order (to read; kept for the frame)
function Integrations.getActive(kindName)
    local frameNumber = ns.frameNumber or 0
    if frameNumber == 0 or activeFrame ~= frameNumber then
        activeByKind, activeFrame = {}, frameNumber
    end
    local active = activeByKind[kindName]
    if not active then
        active = workOutActive(kindName)
        activeByKind[kindName] = active
        noticeChange(kindName, active)
    end
    return active
end

---@return IntegrationDescriptor? integration The integration a provider belongs to
function Integrations.getIntegrationOf(provider)
    return integrationOfProvider[provider]
end

---Counts an error against a provider's integration: said through the game's error handler, and after MAX_ERRORS the
---integration is taken out of play until the player switches it on again.
local function countError(provider)
    local integration = integrationOfProvider[provider]
    local id = integration and integration.id or "?"
    errorCounts[id] = (errorCounts[id] or 0) + 1
    -- (one OneMoreQuest is built on is never stopped: nothing could switch it on again)
    if integration and not integration.isRequired and errorCounts[id] >= MAX_ERRORS and not stopped[id] then
        stopped[id] = true
        Integrations.handleChange()
    end
end

-- The provider whose function runs now, for the error handler below (one handler for every call: no closure each)
local callingProvider

---The error handler of a call into a provider (xpcall's): reports the error while the failing code is still on the
---stack, so the game's error handler (and BugSack) shows the traceback into the other addon's code.
local function reportWithStack(problem)
    local integration = integrationOfProvider[callingProvider]
    if geterrorhandler then
        local id = integration and integration.id or "?"
        geterrorhandler()(string.format("%s (%s): %s", ns.ADDON_TITLE or "OneMoreQuest", id, tostring(problem)))
    end
    return problem
end

---Calls one of a provider's functions, guarded, and says whether it ran: an error is reported with its stack and
---counted against its integration.
---@return boolean isFine It ran without an error (false too when it has no such function)
---@return any ... What it answered (up to three values)
function Integrations.try(provider, functionName, ...)
    local fn = provider[functionName]
    if type(fn) ~= "function" then
        return false
    end
    local previous = callingProvider
    callingProvider = provider
    local isFine, first, second, third = xpcall(fn, reportWithStack, ...)
    callingProvider = previous
    if not isFine then
        countError(provider)
        return false
    end
    return true, first, second, third
end

---Calls one of a provider's functions, guarded: an error is counted against its integration and answers nothing.
---@return any ... What it answered (up to three values), or nothing on an error or when it has no such function
function Integrations.call(provider, functionName, ...)
    local _, first, second, third = Integrations.try(provider, functionName, ...)
    return first, second, third
end

local startedProviders = {} -- [provider] = true once started (startNew)

---Starts each provider of a kind in play that was not started yet: its `start`, given what is passed, guarded, once.
---For a kind whose providers listen from login on: called at login and again when the providers in play change (one
---registered late, one switched on).
function Integrations.startNew(kindName, ...)
    for _, provider in ipairs(Integrations.getActive(kindName)) do
        if not startedProviders[provider] then
            startedProviders[provider] = true
            Integrations.call(provider, "start", ...)
        end
    end
end

---Tells every provider of a kind in play of a moment: each one's function of that name, guarded.
function Integrations.notify(kindName, functionName, ...)
    for _, provider in ipairs(Integrations.getActive(kindName)) do
        Integrations.call(provider, functionName, ...)
    end
end

---@return any answer The first provider of a kind in play whose function answers something (a "chain" asked)
function Integrations.ask(kindName, functionName, ...)
    for _, provider in ipairs(Integrations.getActive(kindName)) do
        local answer = Integrations.call(provider, functionName, ...)
        if answer ~= nil then
            return answer, provider
        end
    end
    return nil
end

---@return string key Which integrations are in play: another key, and what was worked out from them is worked out again
function Integrations.getKey(kindName)
    local parts = {}
    for index, provider in ipairs(Integrations.getActive(kindName)) do
        local integration = integrationOfProvider[provider]
        parts[index] = integration and integration.id or "?"
    end
    return table.concat(parts, ",")
end

---Something changed which integrations are in play: what was kept is worked out again, and every kind is told.
function Integrations.handleChange()
    activeByKind, activeFrame, rankByKind = {}, nil, {}
    previousByKind = {} -- (what is worked out next is the new start: not a change of its own)
    for _, kind in pairs(kinds) do
        if kind.onChange then
            local isFine, problem = pcall(kind.onChange)
            if not isFine and geterrorhandler then
                geterrorhandler()(problem)
            end
        end
    end
    if ns.emit then
        ns.emit("INTEGRATIONS_CHANGED")
    end
    -- (what the screen shows was drawn from the old ones: prices, drop rates, texts, lines)
    if ns.isLoggedIn and ns.queueRefresh then
        ns.queueRefresh()
    end
end

---Works out every kind's providers in play again, and tells the kinds only if that changed: another addon loaded after
---login (a load-on-demand one, or one loaded by hand) may bring its integration into play. Most that load then are the
---game's own (its talents, its auction house), which change nothing: nothing kept is forgotten for them.
function Integrations.recheck()
    activeByKind, activeFrame = {}, nil
    for kindName in pairs(kinds) do
        Integrations.getActive(kindName)
    end
end

ns.on("OTHER_ADDON_LOADED", Integrations.recheck)

---@return string? about What an integration brings, as shown: OneMoreQuest's own translated, another addon's as it
---wrote it
function Integrations.getAbout(integration)
    if not integration.about or not Integrations.isBuiltIn(integration) then
        return integration.about
    end
    return ns.L(integration.about)
end

---@return string? status What the player should know of an integration now, besides its state: its own word, else
---(while it is in play) what the kinds it gives say of it
function Integrations.getStatus(integration)
    if integration.getStatus then
        local isFine, status = pcall(integration.getStatus)
        if isFine and type(status) == "string" and status ~= "" then
            return status
        end
    end
    if Integrations.getState(integration) ~= "active" then
        return nil
    end
    for kindName, provider in pairs(integration.providers) do
        local kind = kinds[kindName]
        if kind and kind.describe then
            local isFine, status = pcall(kind.describe, provider)
            if isFine and type(status) == "string" then
                return status
            end
        end
    end
    return nil
end

---@return number count Errors counted against an integration this session (for the settings and the tests)
function Integrations.getErrorCount(id)
    return errorCounts[id] or 0
end

---@return string label What a kind gives, as the settings name it (in English, translated where shown)
function Integrations.getKindLabel(kindName)
    local kind = kinds[kindName]
    return kind and kind.label or kindName
end

---@return string[] labels What an integration gives, each kind's name, in a stable order
function Integrations.getKindLabels(integration)
    local labels = {}
    for kindName in pairs(integration.providers) do
        if kinds[kindName] and kinds[kindName].label then
            labels[#labels + 1] = kinds[kindName].label
        end
    end
    table.sort(labels)
    return labels
end

-- Where an integration stands, as the settings say it (in English, translated where shown)
local STATE_WORDS = {
    active = "On.",
    off = "Switched off.",
    waiting = "Not in use now.", -- (its addon is on; its own getStatus says why: Leatrix Maps' map not unlocked)
    absent = "Its addon is not enabled. It switches on by itself once you enable the addon.",
    stopped = "Stopped after errors. Switch it on to try again.",
    replaced = "Stands aside: the addon now works with OneMoreQuest itself.",
}

---@return string words Where an integration stands, in words
function Integrations.describeState(integration)
    local state = Integrations.getState(integration)
    if integration.isRequired and state == "active" then
        return "Always on: OneMoreQuest is built on it."
    end
    return STATE_WORDS[state]
end

---@return { kind: string, label: string, integrations: IntegrationDescriptor[] }[] shared The kinds more than one
---integration in play gives, where their order matters (a chain's first answer, a pick's one), by name; each kind's
---integrations in the order they are asked. A kind's isShared leaves out those that never compete (a narration in
---another language than OneMoreQuest speaks).
function Integrations.getSharedKinds()
    local shared = {}
    for kindName, kind in pairs(kinds) do
        if kind.label and not kind.isOrderFixed and (kind.policy == "chain" or kind.policy == "pick") then
            local found = {}
            -- (a pick's one in play alone: its order among all of them, by the same rank)
            local candidates = kind.policy == "pick" and workOutActive(kindName, true)
                or Integrations.getActive(kindName)
            for _, provider in ipairs(candidates) do
                local integration = integrationOfProvider[provider]
                local isShared = not kind.isShared or kind.isShared(provider)
                if integration and not integration.isInternal and isShared then
                    found[#found + 1] = integration
                end
            end
            if #found > 1 then
                shared[#shared + 1] = { kind = kindName, label = kind.label, integrations = found }
            end
        end
    end
    table.sort(shared, function(first, second)
        return first.label < second.label
    end)
    return shared
end

---@return string? id The integration asked first for a kind now (its provider first in play)
function Integrations.getFirstId(kindName)
    local first = Integrations.getActive(kindName)[1]
    local integration = first and integrationOfProvider[first]
    return integration and integration.id or nil
end

---The player's choice: this integration is asked first for a kind (kept with the settings); the others follow in
---their own order.
function Integrations.setFirst(kindName, id)
    Integrations.setOrder(kindName, { id })
end

---The player's order for a kind: these integrations asked in this order, any other after them in its own.
---@param ids string[]
function Integrations.setOrder(kindName, ids)
    ns.settings.integrationOrder = type(ns.settings.integrationOrder) == "table" and ns.settings.integrationOrder or {}
    ns.settings.integrationOrder[kindName] = ids
    Integrations.handleChange()
end

---@return { label: string, text: string, state: string }[] integrations The integrations whose addon is loaded, for
---the About page: each one's name, what it brings, and anything the player should know now
function Integrations.describe()
    local described = {}
    for _, integration in ipairs(integrations) do
        local state = Integrations.getState(integration)
        if integration.about and state ~= "waiting" and state ~= "absent" and state ~= "replaced" then
            local status = Integrations.getStatus(integration)
            local text = Integrations.getAbout(integration) .. (status and (" " .. status) or "")
            described[#described + 1] = { label = integration.label, text = text, state = state }
        end
    end
    return described
end
