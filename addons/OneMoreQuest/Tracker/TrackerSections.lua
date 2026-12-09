local _, ns = ...

-- Other addons' own things in the tracker, under the quests: a crafting addon's reagents still to gather, say. Each
-- such addon is an integration of the kind "tracker" (Integrations.lua), and every one in play is drawn, in order:
-- its sections, each a heading the player can fold as a zone's, and lines under it, with a count (have / need), an
-- icon and a click of the addon's own. What an addon gives is checked and copied (texts cut, counts whole numbers)
-- and kept: it is asked again only once it said something changed (the function it is started with) or the
-- integrations in play changed, never as the tracker is drawn again for nothing new (every few yards walked).
local TrackerSections = {}
ns.TrackerSections = TrackerSections

local Integrations = ns.Integrations
local LIMITS = { sections = 8, lines = 20, title = 60, text = 120, id = 64, count = 1000000, path = 200 }

local isCreated = false -- the login settled: an addon that comes later is started at once
local isStale = true -- the sections kept are to be asked again at the next drawing
local shownSections = {} ---@type TrackerShownSection[] What every addon in play gave, as last asked

-- Checking what another addon gives ----------------------------------------------------------------------------------

---@return number|string|nil id A line's or a section's own name for it, which goes back to its addon on a click: a
---number, or a text cut to a length
local function cleanId(value)
    if type(value) == "number" and value == value and math.abs(value) < 2 ^ 53 then
        return value
    end
    if type(value) == "string" and value ~= "" then
        return value:sub(1, LIMITS.id)
    end
    return nil
end

---@return number? count A whole number from 0 to a million; nil for anything else
local function cleanCount(value)
    if type(value) ~= "number" or value ~= value then
        return nil
    end
    return math.max(0, math.min(LIMITS.count, math.floor(value)))
end

---@return number? itemId An item's id: a whole number above 0
local function cleanItemId(value)
    if type(value) == "number" and value >= 1 and value < 2 ^ 31 then
        return math.floor(value)
    end
    return nil
end

---@return number|string|nil icon A texture: a file's id, or its path (no escape codes)
local function cleanIcon(value)
    if type(value) == "number" and value >= 1 and value < 2 ^ 31 then
        return math.floor(value)
    end
    if type(value) == "string" and value ~= "" and #value <= LIMITS.path and not value:find("|", 1, true) then
        return value
    end
    return nil
end

---@return number|string|nil icon An item's own icon, as the game has it
local function getItemIcon(itemId)
    if not (itemId and C_Item and C_Item.GetItemIconByID) then
        return nil
    end
    local isFine, icon = pcall(C_Item.GetItemIconByID, itemId)
    return isFine and cleanIcon(icon) or nil
end

---@class TrackerLine
---@field id number|string? Its addon's name for it: given back on a click (a line without one takes no clicks)
---@field text string
---@field have number? With need: how many the player has
---@field need number? How many are needed (1 or more); without it, the line has no count
---@field icon number|string? A texture before the text
---@field itemId number? The item it is about: its icon where none is given, its tooltip on a hover
---@field isDone boolean Greyed: what it asks is done (have reached need, or its addon said so)

---@return TrackerLine? line A line from another addon, checked and copied; nil without a text
local function cleanLine(given)
    if type(given) ~= "table" then
        return nil
    end
    local text = Integrations.cleanText(given.text, LIMITS.text)
    if not text then
        return nil
    end
    local need = cleanCount(given.need)
    need = need and need >= 1 and need or nil
    local have = need and (cleanCount(given.have) or 0) or nil
    local itemId = cleanItemId(given.itemId)
    return {
        id = cleanId(given.id),
        text = text,
        have = have,
        need = need,
        itemId = itemId,
        icon = cleanIcon(given.icon) or getItemIcon(itemId),
        isDone = given.isDone == true or (need ~= nil and have >= need),
    }
end

---@class TrackerSection
---@field id number|string Its addon's name for it (its title, where it gave none): its fold is kept by it
---@field title string
---@field lines TrackerLine[]

---@return TrackerSection? section A section from another addon, checked and copied; nil without a title
local function cleanSection(given)
    if type(given) ~= "table" then
        return nil
    end
    local title = Integrations.cleanText(given.title, LIMITS.title)
    if not title then
        return nil
    end
    local section = { id = cleanId(given.id) or title, title = title, lines = {} }
    for _, givenLine in ipairs(type(given.lines) == "table" and given.lines or {}) do
        local line = cleanLine(givenLine)
        if line then
            section.lines[#section.lines + 1] = line
        end
        if #section.lines >= LIMITS.lines then
            break
        end
    end
    return section
end

---What an addon's getSections answers, checked and copied: a list of sections, at most eight, each of at most
---twenty lines; anything not in that shape left out.
---@return TrackerSection[]? sections
function TrackerSections.cleanSections(given)
    if type(given) ~= "table" then
        return nil
    end
    local sections = {}
    for _, givenSection in ipairs(given) do
        local section = cleanSection(givenSection)
        if section then
            sections[#sections + 1] = section
        end
        if #sections >= LIMITS.sections then
            break
        end
    end
    return sections
end

-- Asking -------------------------------------------------------------------------------------------------------------

---An addon said its things changed: they are asked again when the tracker is drawn, soon.
local function handleChange()
    isStale = true
    if ns.Tracker and ns.Tracker.queueRefresh then
        ns.Tracker.queueRefresh()
    end
end

---Starts the addons in play not started yet: each is given the function that says its things changed.
local function startProviders()
    Integrations.startNew("tracker", handleChange)
end

-- An addon's own things in the tracker: an integration of the kind "tracker"
---@class TrackerProvider
---@field getSections fun(): TrackerSection[]? What it shows now (asked once it said something changed)
---@field start fun(onChange: fun())? Called once it is in play, with what it calls when its things changed
---@field onClick fun(sectionId: number|string, lineId: number|string?, mouseButton: string)? A click on one of its
---lines that has an id, or a right click on its heading (lineId nil)
local Clean = Integrations.Clean
Integrations.defineKind("tracker", {
    policy = "merge",
    label = "Tracker lines",
    required = { "getSections" },
    onChange = function()
        isStale = true
        if isCreated then
            startProviders()
        end
    end,
    outside = {
        getSections = { answer = TrackerSections.cleanSections, isRequired = true },
        start = { answer = Clean.nothing },
        onClick = { answer = Clean.nothing },
    },
})

---@class TrackerShownSection
---@field provider table The addon's provider, which a click goes back to
---@field key string Its fold's key in the settings: the integration's id and the section's
---@field section TrackerSection
---@field group string? The heading it comes under, in English (one of OneMoreQuest's own parts: "Professions")

---Asks every addon in play for its things again.
local function collect()
    -- (fresh first: an addon that says its things changed while it is asked is asked again at the next drawing)
    isStale = false
    shownSections = {}
    for _, provider in ipairs(Integrations.getActive("tracker")) do
        local sections = Integrations.call(provider, "getSections")
        local integration = Integrations.getIntegrationOf(provider)
        local prefix = (integration and integration.id or "?") .. ":"
        -- (a group only OneMoreQuest's own sources name: another addon's provider is a copy without one)
        local group = type(provider.group) == "string" and provider.group or nil
        for _, section in ipairs(type(sections) == "table" and sections or {}) do
            shownSections[#shownSections + 1] =
                { provider = provider, key = prefix .. section.id, section = section, group = group }
        end
    end
end

---@return TrackerShownSection[] sections What the tracker shows of other addons, in order (to read): asked again
---only when something changed
function TrackerSections.getShown()
    if isStale then
        collect()
    end
    return shownSections
end

---@return boolean isCollapsed The player folded the section
function TrackerSections.isCollapsed(shown)
    return ns.settings.collapsedTrackerSections[shown.key] == true
end

---Folds or unfolds a section, as a click on its heading does (kept with the settings).
function TrackerSections.toggleCollapsed(shown)
    local collapsed = ns.settings.collapsedTrackerSections
    collapsed[shown.key] = not collapsed[shown.key] or nil
end

---@return boolean isCollapsed The player folded a group (Professions) with its heading
function TrackerSections.isGroupCollapsed(group)
    return ns.settings.collapsedTrackerSections["group:" .. group] == true
end

---Folds or unfolds a group, as a click on its heading does (kept with the settings).
function TrackerSections.toggleGroupCollapsed(group)
    local collapsed = ns.settings.collapsedTrackerSections
    collapsed["group:" .. group] = not collapsed["group:" .. group] or nil
end

---Gives a click to the section's addon: on one of its lines that has an id, or a right click on its heading.
---@param line TrackerLine? nil for the heading
function TrackerSections.click(shown, line, mouseButton)
    if line and line.id == nil then
        return
    end
    Integrations.call(shown.provider, "onClick", shown.section.id, line and line.id, mouseButton)
end

---@return table owner What a section's menu opens at: the row clicked (under the mouse), else the tracker
function TrackerSections.getMenuOwner()
    local focus = GetMouseFoci and GetMouseFoci()[1]
    return focus or ns.Tracker.getFrame()
end

---The tooltip of a line about an item: the item's own.
---@return boolean isShown
function TrackerSections.showTooltip(owner, line)
    if not (line and line.itemId and GameTooltip and GameTooltip.SetItemByID) then
        return false
    end
    GameTooltip:SetOwner(owner, ns.Tracker.getTooltipAnchor())
    GameTooltip:SetItemByID(line.itemId)
    GameTooltip:Show()
    return true
end

ns.registerModule({
    name = "TrackerSections",
    create = function()
        isCreated = true
        startProviders()
    end,
})
