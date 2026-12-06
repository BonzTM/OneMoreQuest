local _, ns = ...

-- Quest texts (titles, objectives, stories) in the player's language, from a translation addon they have
-- installed: the game has no Czech client, so the game's quest texts are English and only such an addon knows
-- them in Czech. Each addon OneMoreQuest can read is an integration giving the kinds below, registered through the
-- public API: OneMoreQuest's own, one file each under Integrations\, or the addon's own registration. At login
-- every provider in play is started; each text then comes from the first of them that translates at that moment
-- (an addon loaded but switched off in its own settings passes to the next one). With none, every text stays as the
-- game and the database give it.
--
-- A provider is for one language: it is used only while OneMoreQuest speaks that language (Locale.getLanguage),
-- so a Czech one never puts Czech in an English OneMoreQuest. It may offer quest texts, a narration (voice), or
-- both: one with a narration only (an English voice pack, say) leaves the texts to the others.
--
-- What is asked for is shown only: the quests' English titles and objectives stay in the quest records for
-- everything that compares, matches or saves them (the database's names, chat links, the chronicle's saved data).
--
---@class QuestTextProvider A "translation" provider, as the public API copies it
---@field name string Its integration's id: "AzerothCesky"
---@field label string The addon's name as players know it: "Azeroth česky"
---@field language string The language it gives, as OneMoreQuest's setting names it: "cs", "en"
---@field start (fun(onChange: fun()))? Starts listening; onChange when the addon's settings or readiness change
---@field isOn (fun(): boolean)? The addon translates now (turned on, ready, its quest texts not switched off);
---only with getTitle
---@field getTitle (fun(questId: number, english: string, isInLog: boolean): string?)? Without it, no quest texts
---@field getObjective fun(questId: number, text: string, fulfilled: number, required: number, kind: string?, objectiveCount: number): string?
---The objective's line as the game writes it ("Kraul Guano: 3/12"), translated the same way; kind is the game's
---objective type ("monster", "item"...), objectiveCount how many objectives the quest has
---@field getObjectives fun(questId: number, english: string): string? The quest's "what it asks" text
---@field getDescription (fun(questId: number, english: string): string?)? The quest's story, when the addon has it
---@field voice QuestVoice? The addon's quest narration, when it has one
---@field getSettingsKey (fun(): string)? For an addon that announces no changes: its settings in a word, read
---on every question, so a change of them is noticed at once

---@class QuestVoice A translation addon's narration of quests, played by the addon itself (its queue, its player)
---@field isOn fun(): boolean Its narration is turned on
---@field start fun(onChange: fun()) Starts listening; onChange when something starts, stops or joins the queue
---@field hasRecording fun(questId: number): boolean
---@field getState fun(questId: number): string, number? "idle", "playing", "paused" or "queued" and its place
---@field play fun(questId: number) Plays it now, interrupting what plays; the queue waits
---@field queue fun(questId: number) Adds it to the end of the queue
---@field stop fun(questId: number) Stops it, or takes it off the queue

local MAX_CACHED = 4000 -- answers kept: a quest's title and its objectives' lines; more starts over

local QuestText = {
    started = {}, ---@type QuestTextProvider[] Those started at login, in their order
    active = nil, ---@type QuestTextProvider? The one whose answers are kept now
    cache = {}, -- [field:questId:what was asked] = the translation, or false for none
    cachedCount = 0,
    settingsKeys = {}, -- [provider] = its settings when its answers were kept
}
ns.QuestText = QuestText

local Integrations = ns.Integrations
local Clean = Integrations.Clean
local isStarted = {} -- [provider] = true once started (QuestText.start)
local hasStarted = false -- the translation addons were started at login (QuestText.start)
local describeStatus -- (below: what its row in the settings says of a translation addon now)
local startLate -- (below: starts one that came into play after login)

local VOICE_STATES = { idle = true, playing = true, paused = true, queued = true }

---@return string? problem Why a translation or narration in this language cannot be used: none given, or one
---OneMoreQuest does not speak (it would never be asked)
local function findLanguageProblem(language)
    local known = {}
    for _, choice in ipairs(ns.Locale and ns.Locale.LANGUAGES or {}) do
        if choice.value == language then
            return nil
        end
        known[#known + 1] = choice.value
    end
    if #known == 0 then
        return nil -- (no languages to check against)
    end
    return string.format("needs its language, one OneMoreQuest speaks (%s)", table.concat(known, ", "))
end

---@return string state, number? position A narration's answer from another addon, in the shape read here
local function cleanVoiceState(state, position)
    if not VOICE_STATES[state] then
        return "idle"
    end
    local isPosition = type(position) == "number" and position >= 1 and position < 1e6 -- (not NaN, not inf)
    return state, isPosition and math.floor(position) or nil
end

-- The translation addons are integrations (Integrations.lua) of two kinds: "translation" for quest texts, "voice"
-- for a narration (a provider's voice, which keeps its addon as its owner). Each is asked in the player's order. A
-- new one forgets the answers kept, and one that came into play after login is started.
Integrations.defineKind("translation", {
    policy = "chain",
    label = "Quest texts",
    onChange = function()
        QuestText.cache, QuestText.cachedCount = {}, 0
        startLate()
    end,
    -- From another addon (the public API): its texts cut to a length, the rest as read here
    outside = {
        language = { value = Clean.text(8), isRequired = true },
        isOn = { answer = Clean.flag, isRequired = true },
        getTitle = { answer = Clean.text(200), isRequired = true },
        getObjective = { answer = Clean.text(400) },
        getObjectives = { answer = Clean.text(4000) },
        getDescription = { answer = Clean.text(8000) },
        start = { answer = Clean.nothing },
        getSettingsKey = { answer = Clean.text(200) },
    },
    ---An addon's quest texts carry its name and its narration; ones in a language OneMoreQuest does not speak are refused
    prepare = function(provider, descriptor)
        provider.name, provider.label = descriptor.id, descriptor.label
        provider.voice = descriptor.providers.voice
        return findLanguageProblem(provider.language)
    end,
    describe = function(provider)
        return describeStatus(provider)
    end,
    -- (one for another language is never asked now: not one to put first)
    isShared = function(provider)
        return QuestText.isForLanguage(provider)
    end,
})
Integrations.defineKind("voice", {
    policy = "chain",
    label = "Narration",
    required = { "isOn", "hasRecording", "getState", "play", "queue", "stop" },
    onChange = function()
        startLate()
    end,
    outside = {
        language = { value = Clean.text(8) },
        isOn = { answer = Clean.flag },
        hasRecording = { answer = Clean.flag },
        getState = { answer = cleanVoiceState },
        play = { answer = Clean.nothing },
        queue = { answer = Clean.nothing },
        stop = { answer = Clean.nothing },
        start = { answer = Clean.nothing },
    },
    ---An outside narration's owner is the same addon's quest texts; a narration alone stands for itself, in the
    ---language it names
    prepare = function(voice, descriptor)
        local texts = descriptor.providers.translation
        voice.owner = texts
            or { name = descriptor.id, label = descriptor.label, language = voice.language, voice = voice }
        return findLanguageProblem(voice.owner.language)
    end,
    describe = function(voice)
        return describeStatus(voice.owner)
    end,
    isShared = function(voice)
        return QuestText.isForLanguage(voice.owner)
    end,
})

---@return QuestTextProvider[] providers The translation addons in play now, in order: those giving quest texts, then
---those giving only a narration
local function getInPlay()
    local found, isFound = {}, {}
    for _, kindName in ipairs({ "translation", "voice" }) do
        for _, given in ipairs(Integrations.getActive(kindName)) do
            local provider = kindName == "voice" and given.owner or given
            if provider and not isFound[provider] then
                isFound[provider] = true
                found[#found + 1] = provider
            end
        end
    end
    return found
end

---@return QuestTextProvider[] providers The addons giving quest texts, started and in play now (not switched off since)
local function getStartedActive()
    local found = {}
    for _, provider in ipairs(Integrations.getActive("translation")) do
        if isStarted[provider] then
            found[#found + 1] = provider
        end
    end
    return found
end

---Forgets every answer and draws again: the addon's settings changed, so its answers may have.
function QuestText.handleChange()
    QuestText.cache, QuestText.cachedCount = {}, 0
    -- What holds quest titles worked out (the Available lists) works them out again; then everything is drawn again
    ns.emit("QUEST_TEXT_CHANGED")
    if ns.queueRefresh then
        ns.queueRefresh()
    end
end

---@return boolean isForLanguage The provider gives the language OneMoreQuest speaks now
function QuestText.isForLanguage(provider)
    return provider.language == (ns.Locale and ns.Locale.getLanguage() or "en")
end

---Starts over when the provider's settings changed since its answers were kept (for one that does not say).
local function checkSettings(provider)
    if not provider.getSettingsKey then
        return
    end
    local isFine, settingsKey = Integrations.try(provider, "getSettingsKey")
    local known = QuestText.settingsKeys[provider]
    if isFine and settingsKey ~= known then
        QuestText.settingsKeys[provider] = settingsKey
        if known ~= nil then
            QuestText.handleChange()
        end
    end
end

---Starts one translation addon: it listens from now on. One that fails to start is passed over.
---@return boolean isStarted
local function startProvider(provider)
    if provider.start and not Integrations.try(provider, "start", QuestText.handleChange) then
        return false
    end
    QuestText.started[#QuestText.started + 1] = provider
    isStarted[provider] = true
    checkSettings(provider) -- known from the start, so the first lists drawn are not started over
    if provider.voice then
        -- Something started, stopped or joined the queue: the buttons show it at the next drawing
        Integrations.call(provider.voice, "start", function()
            if ns.queueRefresh then
                ns.queueRefresh()
            end
        end)
    end
    return true
end

---Starts every translation addon in play, once every addon has loaded.
function QuestText.start()
    QuestText.started, isStarted, hasStarted = {}, {}, true
    for _, provider in ipairs(getInPlay()) do
        startProvider(provider)
    end
    QuestText.active = QuestText.getActive()
    QuestText.handleChange()
end

---Starts a translation addon that came into play after login: one registered late (the public API), or one the
---player switched on in the settings.
function startLate()
    if not hasStarted then
        return
    end
    local isAnyStarted = false
    for _, provider in ipairs(getInPlay()) do
        if not isStarted[provider] then
            isAnyStarted = startProvider(provider) or isAnyStarted
        end
    end
    if isAnyStarted then
        QuestText.handleChange()
    end
end

---@return QuestTextProvider? provider The provider that translates now: the first started one that is on; nil when
---quest texts stay English
function QuestText.getActive()
    for _, provider in ipairs(getStartedActive()) do
        local isOn = provider.getTitle and QuestText.isForLanguage(provider) and Integrations.call(provider, "isOn")
        if isOn then
            return provider
        end
    end
    return nil
end

---@return string? translation An answer of the provider, kept until its settings change; nil when it has none
local function ask(key, method, ...)
    for _, started in ipairs(QuestText.started) do
        checkSettings(started) -- an addon that announces nothing: its switch is noticed here
    end
    local provider = QuestText.getActive()
    if provider ~= QuestText.active then
        -- Another addon translates now (one switched off or on): the answers kept were the other's
        QuestText.active = provider
        QuestText.handleChange()
    end
    if not provider or not provider[method] then
        return nil
    end
    local known = QuestText.cache[key]
    if known == nil then
        local answer = Integrations.call(provider, method, ...)
        known = type(answer) == "string" and answer ~= "" and answer or false
        if QuestText.cachedCount >= MAX_CACHED then
            QuestText.cache, QuestText.cachedCount = {}, 0
        end
        QuestText.cache[key], QuestText.cachedCount = known, QuestText.cachedCount + 1
    end
    return known or nil
end

---@param isInLog boolean? The quest is in the player's log (the addon may read it from the game then)
---@return string title The quest's title in the player's language, else the English one given
function QuestText.getTitle(questId, english, isInLog)
    if type(english) ~= "string" or not questId then
        return english
    end
    -- (whether it is in the log is part of the asking: the addon may read a quest in the log from the game, so one
    -- asked before it was taken may have another answer once it is)
    return ask(
        "title:" .. questId .. (isInLog and ":log:" or ":") .. english,
        "getTitle",
        questId,
        english,
        isInLog == true
    ) or english
end

---@return string? name A quest's name from the database as shown: translated when a translation addon has it
function QuestText.getQuestName(questId)
    local english = ns.Database.getQuestField(questId, "name")
    return english and QuestText.getTitle(questId, english, ns.QuestState.isInLog(questId)) or nil
end

---@param text string? The objective's line as the game writes it: "Kraul Guano: 3/12"
---@param kind string? The game's objective type: "monster", "item", "object", "event"...
---@param objectiveCount number? How many objectives the quest has
---@return string? line The line in the player's language, else the one given
function QuestText.getObjective(questId, text, fulfilled, required, kind, objectiveCount)
    if type(text) ~= "string" or text == "" or not questId then
        return text
    end
    -- (the quest's number set apart from the line: quest 1's "28/30 ..." and quest 12's "8/30 ..." were one key)
    local key = "objective:" .. questId .. ":" .. text .. ":" .. (fulfilled or 0) .. "/" .. (required or 0)
    return ask(key, "getObjective", questId, text, fulfilled or 0, required or 0, kind, objectiveCount or 1) or text
end

---@return string text The quest's "what it asks" text in the player's language, else the English one given
function QuestText.getObjectives(questId, english)
    if type(english) ~= "string" or english == "" or not questId then
        return english
    end
    return ask("objectives:" .. questId .. ":" .. english, "getObjectives", questId, english) or english
end

---@return string? story The quest's story in the player's language, else the English one given
function QuestText.getDescription(questId, english)
    if type(english) ~= "string" or english == "" or not questId then
        return english
    end
    return ask("description:" .. questId .. ":" .. english, "getDescription", questId, english) or english
end

---@return boolean isTranslating Quest texts come from a translation addon now, so they may need Czech letters
function QuestText.isTranslating()
    return QuestText.getActive() ~= nil
end

-- Narration: a translation addon that has recordings of quests plays them in its own player and queue;
-- OneMoreQuest only asks and shows. Chosen apart from the texts: the first started addon whose narration is on.

---@return QuestVoice? voice
---@return QuestTextProvider? provider The addon it belongs to
function QuestText.getVoice()
    for _, voice in ipairs(Integrations.getActive("voice")) do
        local provider = voice.owner
        if provider and isStarted[provider] and QuestText.isForLanguage(provider) then
            if Integrations.call(voice, "isOn") then
                return voice, provider
            end
        end
    end
    return nil
end

---@return string? state Nil when the quest has no recording (or no addon narrates); else "idle", "playing",
---"paused" or "queued"
---@return number? position Its place in the queue, when queued
function QuestText.getVoiceState(questId)
    local voice = questId and QuestText.getVoice()
    if not voice then
        return nil
    end
    if not Integrations.call(voice, "hasRecording", questId) then
        return nil
    end
    local state, position = Integrations.call(voice, "getState", questId)
    return state or "idle", position
end

---The narration button's click: plays the quest now, or stops it while it plays.
---@return boolean isDone
function QuestText.toggleVoice(questId)
    local voice, state = QuestText.getVoice(), QuestText.getVoiceState(questId)
    if not (voice and state) then
        return false
    end
    return (Integrations.try(voice, state == "playing" and "stop" or "play", questId))
end

---The other click: adds the quest to the end of the queue, or takes it off.
---@return boolean isDone
function QuestText.toggleVoiceQueue(questId)
    local voice, state = QuestText.getVoice(), QuestText.getVoiceState(questId)
    if not (voice and state) then
        return false
    end
    return (Integrations.try(voice, state == "queued" and "stop" or "queue", questId))
end
---Adds the narration's entries to a quest's right-click menu, when the quest has a recording: play it now (or stop
---it), and add it to the queue (or take it off).
function QuestText.addVoiceMenuItems(root, questId)
    local state = QuestText.getVoiceState(questId)
    if not state then
        return
    end
    root:CreateDivider()
    local isPlaying = state == "playing"
    ns.Widgets.setMenuIcon(
        root:CreateButton(ns.L(isPlaying and "Stop the narration" or "Play the narration"), function()
            QuestText.toggleVoice(questId)
        end),
        "voice"
    )
    if not isPlaying then
        ns.Widgets.setMenuIcon(
            root:CreateButton(
                ns.L(state == "queued" and "Take the narration off the queue" or "Queue the narration"),
                function()
                    QuestText.toggleVoiceQueue(questId)
                end
            ),
            "voice"
        )
    end
end
-- The narration's mark, in the colours the narrating addon's own buttons use: gold while it plays or waits paused,
-- blue while it waits in the queue
QuestText.VOICE_ICON = "Interface\\Common\\VoiceChat-Speaker"
QuestText.VOICE_COLORS =
    { playing = { 1, 0.82, 0 }, paused = { 0.8, 0.66, 0.2 }, queued = { 0.55, 0.72, 1 }, idle = { 0.7, 0.7, 0.7 } }

---The narration mark's tooltip: where the quest's narration is, and what the clicks do.
function QuestText.showVoiceTooltip(owner, questId)
    local state, position = QuestText.getVoiceState(questId)
    if not state then
        return
    end
    local _, provider = QuestText.getVoice()
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(ns.L("Narration by %s", provider and provider.label or "?"), 1, 0.82, 0)
    if state == "playing" then
        GameTooltip:AddLine(ns.L("Playing now. Click to stop it; the queue goes on."), 1, 1, 1, true)
    elseif state == "queued" then
        GameTooltip:AddLine(ns.L("Number %d in the queue. Click to play it now.", position or 1), 1, 1, 1, true)
        GameTooltip:AddLine(ns.L("Right-click to take it off the queue"), 0.6, 0.6, 0.6, true)
    else
        GameTooltip:AddLine(ns.L("Click to play it now"), 1, 1, 1, true)
    end
    GameTooltip:Show()
end
---@return string? languageName A language as the About page's choice names it ("Čeština"), nil when unknown
local function getLanguageName(language)
    for _, choice in ipairs(ns.Locale and ns.Locale.LANGUAGES or {}) do
        if choice.value == language then
            return choice.label
        end
    end
    return nil
end

---@return boolean isOn The provider's quest texts or its narration are on in its own settings
local function isProviderOn(provider)
    local isTextOn = false
    if provider.getTitle then
        isTextOn = Integrations.call(provider, "isOn") and true or false
    end
    local isVoiceOn = false
    if provider.voice then
        isVoiceOn = Integrations.call(provider.voice, "isOn") and true or false
    end
    return isTextOn or isVoiceOn
end

---@return string status What its row in the settings says of a translation addon now: whether it is used, and why not
function describeStatus(provider)
    if not QuestText.isForLanguage(provider) then
        return ns.L("Used while OneMoreQuest is in %s.", getLanguageName(provider.language) or provider.language)
    elseif not isProviderOn(provider) then
        return ns.L("Switched off in its own settings.")
    end
    return ns.L("In use.")
end

-- Translation addons are for one language each: those of the new one take over, their answers asked afresh
ns.on("LANGUAGE_CHANGED", function()
    QuestText.active = QuestText.getActive()
    QuestText.handleChange()
end)
-- Every addon has loaded by login: the translation addons that are installed and on are found then
ns.registerModule({ name = "QuestText", create = QuestText.start })
