local _, ns = ...

-- The settings' Integrations page: every other addon OneMoreQuest works with, laid out as its design's mockup.
--   A row of the game's slabs keeps the list to where they stand: all, on, off, each with its count.
--   They come under carved plates by what they give (quest texts and narration, quest data and worth, the map and
--   window, nameplates and the tracker, the group), each a row: its addon's icon (its TOC's IconTexture, else its
--   initial in a frame), its name with a badge saying who made it (built in, its own, a bridge), what it brings, what
--   it gives as chips, where it stands in its colour, and its switch at the right; the whole row takes the click.
--   Those whose addon is not enabled in the game are kept apart, in a folder folded shut under the rest: off, with no
--   switch, as they come into play by themselves once the addon is enabled.
--   Under them, for each kind more than one in play gives, which is asked first, with the game's red Change button.
-- The page draws on the settings' own parts (SettingsView.parts), so it looks like every other page there.
local Log = ns.Log
local Style, State, SettingsView = ns.LogStyle, ns.LogState, ns.LogSettingsView
local COLORS, PADDING = Style.COLORS, Style.PADDING

local SettingsIntegrations = {}
ns.LogSettingsIntegrations = SettingsIntegrations

local LAYOUT = {
    iconSize = 32,
    textLeft = 44, -- a row's words start after its icon
    switchRoom = 80, -- kept at a row's right for its switch and its word
    tagHeight = 14,
    tagInset = 5,
    tagGap = 4,
    badgeFontSize = 9,
    chipFontSize = 10,
    lineHeight = 17,
}
local ICON_RIM, ICON_EDGE, ICON_GROUND = { 0.42, 0.29, 0.15 }, { 0, 0, 0 }, { 0.2, 0.15, 0.08 }
local INITIAL_COLOR = { 0.79, 0.70, 0.49 }

-- The filter: which integrations the page lists, by where they stand. One waiting for its addon to be ready is
-- switched on; one whose addon is not enabled is in the folder, under no filter.
local FILTERS = {
    { value = "all", label = "All %d" },
    { value = "active", label = "On %d" },
    { value = "off", label = "Off %d" },
}
local FILTER_OF_STATE = { active = "active", waiting = "active", off = "off", stopped = "off" }
local shownFilter = "all"
local isFolderOpen = false -- the folder of integrations whose addon is not enabled (shut each session)
local FOLD_OPEN, FOLD_SHUT = "Interface\\Buttons\\UI-MinusButton-Up", "Interface\\Buttons\\UI-PlusButton-Up"

-- The plates the rows come under, by the kinds they give; one giving several comes under the first of them. A kind
-- no plate names (a kind added later) comes under Other.
local PLATES = {
    { title = "Quest texts and narration", kinds = { translation = true, voice = true } },
    { title = "Quest data and worth", kinds = { questData = true, prices = true, lootRates = true, history = true } },
    { title = "Map and window", kinds = { mapView = true, moments = true, waypoints = true } },
    { title = "Nameplates and tracker", kinds = { nameplates = true, tracker = true, trackerButtons = true } },
    { title = "Group", kinds = { partySync = true, announce = true } },
    { title = "Other", kinds = {} },
}
local OTHER_PLATE = PLATES[#PLATES]

local parts -- the settings' own drawing parts (SettingsView.parts), taken at the first drawing
local iconByAddon = {} -- [addon folder] = its TOC's icon, or false: read once

-- What is shown --------------------------------------------------------------------------------------------------------

---@return boolean isListed The player sees it here: not one of OneMoreQuest's own sources, not one standing aside for
---the addon's own registration
local function isListed(integration)
    return not integration.isInternal and ns.Integrations.getState(integration) ~= "replaced"
end

---@return table<string, number> counts How many are listed under each filter (all, active, off), and how many are
---in the folder (absent)
function SettingsIntegrations.countStates()
    local counts = { all = 0, active = 0, off = 0, absent = 0 }
    for _, integration in ipairs(ns.Integrations.getAll()) do
        if isListed(integration) then
            local state = ns.Integrations.getState(integration)
            local filter = FILTER_OF_STATE[state]
            if filter then
                counts.all = counts.all + 1
                counts[filter] = counts[filter] + 1
            else
                counts.absent = counts.absent + 1
            end
        end
    end
    return counts
end

---@return table plate The plate an integration comes under: the first naming a kind it gives
local function getPlate(integration)
    for _, plate in ipairs(PLATES) do
        for kindName in pairs(integration.providers) do
            if plate.kinds[kindName] then
                return plate
            end
        end
    end
    return OTHER_PLATE
end

local function compareLabels(first, second)
    return first.label:lower() < second.label:lower()
end

---@param filter string "all", "active" or "off"
---@return { title: string, integrations: IntegrationDescriptor[] }[] plates The listed integrations the filter keeps,
---under their plates in order, by name within each (not those in the folder)
function SettingsIntegrations.getPlates(filter)
    local byPlate = {}
    for _, integration in ipairs(ns.Integrations.getAll()) do
        local stateFilter = FILTER_OF_STATE[ns.Integrations.getState(integration)]
        if isListed(integration) and stateFilter and (filter == "all" or stateFilter == filter) then
            local plate = getPlate(integration)
            byPlate[plate] = byPlate[plate] or {}
            table.insert(byPlate[plate], integration)
        end
    end
    local plates = {}
    for _, plate in ipairs(PLATES) do
        local listed = byPlate[plate]
        if listed then
            table.sort(listed, compareLabels)
            plates[#plates + 1] = { title = plate.title, integrations = listed }
        end
    end
    return plates
end

---@return IntegrationDescriptor[] absent The listed ones whose addon is not enabled, by name: the folder's
function SettingsIntegrations.getAbsent()
    local absent = {}
    for _, integration in ipairs(ns.Integrations.getAll()) do
        if isListed(integration) and ns.Integrations.getState(integration) == "absent" then
            absent[#absent + 1] = integration
        end
    end
    table.sort(absent, compareLabels)
    return absent
end

---@return string badge Who made it (in English, translated where shown): OneMoreQuest ("Built in"), the addon itself
---("Its own"), or a third addon bridging the two ("Bridge")
function SettingsIntegrations.getBadge(integration)
    if ns.Integrations.isBuiltIn(integration) then
        return "Built in"
    end
    return (integration.addon == nil or integration.addon == integration.by) and "Its own" or "Bridge"
end

---@return boolean isTicked Its switch shows on: switched on, and not stopped after errors
local function isTicked(integration)
    local state = ns.Integrations.getState(integration)
    return state == "active" or state == "waiting"
end

---The row's click: switched off, or on again (one stopped after errors gets another chance). One OneMoreQuest is
---built on stays on.
function SettingsIntegrations.switch(integration)
    if integration.isRequired then
        return
    end
    ns.Integrations.setEnabled(integration.id, not isTicked(integration))
    ns.SettingsPage.apply()
end

---@return string words Where it stands, and what the player should know of it now
function SettingsIntegrations.describe(integration)
    local words = ns.L(ns.Integrations.describeState(integration))
    local status = ns.Integrations.getStatus(integration)
    return status and (words .. " " .. status) or words
end

---@return string order Which is asked first for a kind, and after it: "1 Auctionator · 2 Pricer"; for a kind used one
---at a time, the one
function SettingsIntegrations.describeOrder(shared)
    local names = {}
    for index, integration in ipairs(shared.integrations) do
        names[index] = integration.label
    end
    if #names == 1 then
        return names[1]
    end
    for index, name in ipairs(names) do
        names[index] = index .. " " .. name
    end
    return table.concat(names, " · ")
end

---The next one in play is asked first for a kind, the first going last: with two they swap, with three each has
---its turn.
function SettingsIntegrations.changeFirst(shared)
    local count = #shared.integrations
    if count < 2 then
        return
    end
    local ids = {}
    for index = 1, count do
        ids[index] = shared.integrations[index % count + 1].id
    end
    ns.Integrations.setOrder(shared.kind, ids)
    ns.SettingsPage.apply()
end

---@return string summary How many are on and off: "6 on, 1 off" (those whose addon is not enabled not counted)
function SettingsIntegrations.summarize()
    local counts = SettingsIntegrations.countStates()
    local words = { ns.Lp(counts.active, "%d on", "%d on") }
    if counts.off > 0 then
        words[#words + 1] = ns.Lp(counts.off, "%d off", "%d off")
    end
    return table.concat(words, ", ")
end

-- Drawing ------------------------------------------------------------------------------------------------------------

---@return string|number? texture An addon's icon from its TOC (a path, or a file's number), nil without one
local function getAddOnIcon(addon)
    if iconByAddon[addon] == nil then
        local icon = ns.getAddOnField(addon, "IconTexture")
        iconByAddon[addon] = type(icon) == "string" and icon ~= "" and (tonumber(icon) or icon) or false
    end
    return iconByAddon[addon] or nil
end

---The integration's addon's icon in its frame, or its name's first letter in an empty one.
local function addIcon(x, y, integration)
    local size = LAYOUT.iconSize
    local texture = getAddOnIcon(integration.addon or integration.by or "")
    if texture then
        State.detail:addFramedIcon(x, y, size, texture)
        return
    end
    State.detail:addRect(x - 2, y - 2, size + 4, size + 4, ICON_RIM, 0)
    State.detail:addRect(x - 1, y - 1, size + 2, size + 2, ICON_EDGE, 1)
    State.detail:addRect(x, y, size, size, ICON_GROUND, 2)
    local initial = integration.label:match("^[%z\1-\127\194-\244][\128-\191]*") or "?"
    State.detail:addText(initial:upper(), x, y + 8, {
        font = "GameFontNormalLarge",
        color = INITIAL_COLOR,
        width = size,
        justify = "CENTER",
        isSingleLine = true,
    })
end

---A small tag: its rim, its ground, its words centred.
---@return number width
local function addTag(x, y, text, look, fontSize)
    local width = math.ceil(parts.measureText(text, "GameFontHighlightSmall", fontSize)) + 2 * LAYOUT.tagInset
    State.detail:addRect(x, y, width, LAYOUT.tagHeight, look.rim, 1)
    State.detail:addRect(x + 1, y + 1, width - 2, LAYOUT.tagHeight - 2, look.ground, 2)
    State.detail:addText(text, x, y + 2, {
        font = "GameFontHighlightSmall",
        fontSize = fontSize,
        color = look.text,
        width = width,
        justify = "CENTER",
        isSingleLine = true,
    })
    return width
end

---Its name in gold, the badge after it, and for a bridge whose it is.
local function addNameLine(y, left, width, integration)
    local _, nameWidth = State.detail:addText(
        integration.label,
        left,
        y,
        { font = "GameFontNormal", color = COLORS.gold, width = width, isSingleLine = true }
    )
    local x = left + math.min(nameWidth, width) + 6
    local badge = SettingsIntegrations.getBadge(integration)
    x = x + addTag(x, y + 1, ns.L(badge), Style.INTEGRATION_BADGE, LAYOUT.badgeFontSize) + 6
    -- (a bridge says whose: for the addon's own, its name says it already)
    if badge == "Bridge" and left + width - x > 20 then
        State.detail:addText(
            ns.L("by %s", integration.by),
            x,
            y + 2,
            { font = "GameFontHighlightSmall", color = COLORS.grey, width = left + width - x, isSingleLine = true }
        )
    end
    return y + LAYOUT.lineHeight
end

---What it gives, one chip for each kind, wrapping to the next line where the room ends.
---@return number y Below them
local function addChips(y, left, width, integration)
    local labels = ns.Integrations.getKindLabels(integration)
    if #labels == 0 then
        return y
    end
    local x = left
    for _, label in ipairs(labels) do
        local text = ns.L(label)
        local chipWidth = math.ceil(parts.measureText(text, "GameFontHighlightSmall", LAYOUT.chipFontSize))
            + 2 * LAYOUT.tagInset
        if x > left and x + chipWidth > left + width then
            x, y = left, y + LAYOUT.tagHeight + LAYOUT.tagGap
        end
        x = x + addTag(x, y, text, Style.INTEGRATION_CHIP, LAYOUT.chipFontSize) + LAYOUT.tagGap
    end
    return y + LAYOUT.tagHeight + 5
end

---The switch at the row's right: the game's minimal checkbox, its word before it. One OneMoreQuest is built on
---shows its tick greyed; one whose addon is not enabled shows its word alone, as nothing can switch it.
local function addSwitch(top, integration)
    local size = parts.CHECK_SIZE
    local boxX = State.detail.width - PADDING - size
    local isOn = isTicked(integration)
    if ns.Integrations.getState(integration) ~= "absent" then
        State.detail:addImage(boxX, top - 4, size, size, parts.CHECK_BOX, nil, nil, 3)
    end
    if isOn then
        local tick = integration.isRequired and parts.CHECK_TICK_DISABLED or parts.CHECK_TICK
        State.detail:addImage(boxX, top - 4, size, size, tick, nil, nil, 4)
    end
    State.detail:addText(ns.L(isOn and "On" or "Off"), boxX - 52, top + 2, {
        font = "GameFontHighlightSmall",
        color = isOn and parts.LABEL or COLORS.grey,
        width = 48,
        justify = "RIGHT",
        isSingleLine = true,
    })
end

local function switchRow(integration)
    SettingsIntegrations.switch(integration)
    Log.refresh()
end

---One integration's row, ruled off from the next.
---@return number y Below it
local function addRow(y, integration)
    local top = y
    local width = State.detail.width - 2 * PADDING
    local textLeft = PADDING + LAYOUT.textLeft
    local textWidth = width - LAYOUT.textLeft - LAYOUT.switchRoom
    y = addNameLine(y, textLeft, textWidth, integration)
    local about = ns.Integrations.getAbout(integration)
    if about then
        local font = { font = "GameFontHighlightSmall", color = parts.NOTE, width = textWidth }
        y = y + State.detail:addText(about, textLeft, y, font) + 4
    end
    y = addChips(y, textLeft, textWidth, integration)
    local color = Style.INTEGRATION_STATE_COLORS[ns.Integrations.getState(integration)] or COLORS.grey
    local statusFont = { font = "GameFontHighlightSmall", color = color, width = textWidth }
    y = y + State.detail:addText(SettingsIntegrations.describe(integration), textLeft, y, statusFont)
    local height = math.max(LAYOUT.iconSize + 4, y - top)
    addIcon(PADDING + 2, top + 2, integration)
    addSwitch(top, integration)
    parts.addRule(top + height + 4)
    if not integration.isRequired and ns.Integrations.getState(integration) ~= "absent" then
        State.detail:addButton(PADDING - 4, top - 4, width + 8, height + 8, switchRow, integration)
    end
    return top + height + 14
end

local function chooseFilter(data)
    shownFilter = data.value
    Log.refresh()
end

---The filter: a row of the game's slabs, each with its count, the one shown lit.
---@return number y Below it
local function addFilter(y)
    local counts = SettingsIntegrations.countStates()
    local labels = {}
    for index, filter in ipairs(FILTERS) do
        labels[index] = ns.L(filter.label, counts[filter.value])
    end
    local room = State.detail.width - 2 * PADDING
    local widths, size = parts.layOutSegments(labels, room)
    if not widths then
        widths, size = {}, 8 -- (words too long for the room: even slabs, the words cut short)
        for index = 1, #labels do
            widths[index] = (room - parts.SEGMENT_GAP * (#labels - 1)) / #labels
        end
    end
    local x = PADDING
    for index, filter in ipairs(FILTERS) do
        local left, width = math.floor(x + 0.5), math.floor(widths[index] + 0.5)
        parts.addSegment(left, y, width, labels[index], size, filter.value == shownFilter, true)
        local data = { value = filter.value, x = left, y = y, width = width }
        State.detail:addButton(
            left,
            y,
            width,
            parts.SEGMENT_HEIGHT,
            chooseFilter,
            data,
            parts.showSegmentGlow,
            nil,
            parts.hideSegmentGlow
        )
        x = x + widths[index] + parts.SEGMENT_GAP
    end
    return y + parts.SEGMENT_HEIGHT + 12
end

local function toggleFolder()
    isFolderOpen = not isFolderOpen
    Log.refresh()
end

---The folder of integrations whose addon is not enabled: a line with the game's +/- and how many, folded shut; open,
---what enables them and their rows.
---@return number y Below it
local function addFolder(y)
    local absent = SettingsIntegrations.getAbsent()
    if #absent == 0 then
        return y
    end
    local width = State.detail.width - 2 * PADDING
    State.detail:addIcon(PADDING + 1, y, 16, isFolderOpen and FOLD_OPEN or FOLD_SHUT)
    local label = ns.Lp(#absent, "%d addon not enabled", "%d addons not enabled")
    local labelFont = { font = "GameFontNormal", color = COLORS.gold, width = width - 24, isSingleLine = true }
    local height = State.detail:addText(label, PADDING + 24, y + 1, labelFont)
    State.detail:addButton(PADDING - 4, y - 4, width + 8, height + 10, toggleFolder)
    y = y + math.max(height, 16) + 10
    if not isFolderOpen then
        return y
    end
    local noteFont = { font = "GameFontHighlightSmall", color = parts.NOTE, width = width }
    local note = ns.L("Enable the addon in the game's AddOns list, and its integration switches on by itself.")
    y = y + State.detail:addText(note, PADDING, y, noteFont) + 12
    for _, integration in ipairs(absent) do
        y = addRow(y, integration)
    end
    return y
end

---For each kind more than one in play gives: its name, which is asked first and after, and the red Change button.
---@return number y Below them
local function addSharedKinds(y)
    local shared = ns.Integrations.getSharedKinds()
    if #shared == 0 then
        return y
    end
    local width = State.detail.width - 2 * PADDING
    y = parts.addHeading(y + 4, ns.L("When several give the same"))
    local noteFont = { font = "GameFontHighlightSmall", color = parts.NOTE, width = width }
    y = y + State.detail:addText(ns.L("Asked first; the others answer what it does not."), PADDING, y - 2, noteFont) + 8
    local buttonText = ns.L("Change")
    local buttonWidth = parts.measureRedButton(buttonText)
    local textWidth = width - buttonWidth - 8
    for _, kind in ipairs(shared) do
        local top = y
        State.detail:addText(
            ns.L(kind.label),
            PADDING,
            y,
            { font = "GameFontNormal", color = COLORS.gold, width = textWidth, isSingleLine = true }
        )
        local orderFont = { font = "GameFontHighlightSmall", color = parts.LABEL, width = textWidth }
        y = y
            + LAYOUT.lineHeight
            + State.detail:addText(SettingsIntegrations.describeOrder(kind), PADDING, y + 17, orderFont)
        parts.addRedButton(PADDING + width - buttonWidth, top + 2, buttonText, function()
            SettingsIntegrations.changeFirst(kind)
        end)
        y = math.max(y, top + 28)
        parts.addRule(y + 2)
        y = y + 12
    end
    return y
end

---Draws the page under its header.
---@return number height
function SettingsIntegrations.draw(y)
    parts = SettingsView.parts
    local width = State.detail.width - 2 * PADDING
    local noteFont = { font = "GameFontHighlightSmall", color = parts.NOTE, width = width }
    y = addFilter(y)
    local plates = SettingsIntegrations.getPlates(shownFilter)
    if #plates == 0 then
        y = y + State.detail:addText(ns.L("None here."), PADDING, y, noteFont) + 10
    end
    for _, plate in ipairs(plates) do
        y = parts.addHeading(y, ns.L(plate.title))
        for _, integration in ipairs(plate.integrations) do
            y = addRow(y, integration)
        end
    end
    y = addFolder(y)
    y = addSharedKinds(y)
    local footnote =
        "Each one works only while its own addon is installed and on. Switched off, OneMoreQuest leaves that addon alone."
    return y + State.detail:addText(ns.L(footnote), PADDING, y + 4, noteFont) + 4
end

---The overview's line for this page: its icon, its name, how many are on and off; a click opens it.
---@return number y Below it
function SettingsIntegrations.addOverviewLine(y)
    parts = SettingsView.parts
    local index, section
    for candidateIndex, candidate in ipairs(ns.SettingsPage.SECTIONS) do
        if candidate.kind == "integrations" then
            index, section = candidateIndex, candidate
        end
    end
    if not section then
        return y
    end
    y = parts.addHeading(y, ns.L("Other addons"))
    local width = State.detail.width - 2 * PADDING
    local textLeft = PADDING + LAYOUT.textLeft
    local textFont =
        { font = "GameFontNormal", color = COLORS.gold, width = width - LAYOUT.textLeft, isSingleLine = true }
    State.detail:addText(ns.L(section.title), textLeft, y, textFont)
    local noteFont = { font = "GameFontHighlightSmall", color = parts.NOTE, width = width - LAYOUT.textLeft }
    local height = LAYOUT.lineHeight
        + State.detail:addText(SettingsIntegrations.summarize(), textLeft, y + 17, noteFont)
    height = math.max(LAYOUT.iconSize + 2, height)
    State.detail:addFramedIcon(PADDING + 2, y + (height - LAYOUT.iconSize) / 2, LAYOUT.iconSize, section.icon)
    parts.addRule(y + height + 4)
    State.detail:addButton(PADDING - 4, y - 4, width + 8, height + 8, function()
        Log.openSettings(index)
    end)
    return y + height + 14
end
