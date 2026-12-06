local _, ns = ...
local CreateFrame = ns.CreateFrame -- (Core: frames made inside an open gamepad window)

-- The quest window's top, over the list: the tabs as pictures from the game's Group Finder (the open road for My
-- quests, the green wilds for Available, a violet hall for Dungeons), each with its mark before its name (the quest
-- log's ?, the ! of quests to pick up, the dungeon's swirl) and its count in the corner (the log's size). The open tab
-- is in full colour, the others dimmed; no frame round any of them. With a controller, LB and RB stand at the
-- row's two ends (they step from tab to tab).
-- Over the settings and the chronicle, whose sections are narrower than three tabs, the row is one way back instead:
-- the tab left for them, named after the game's back arrow, with its count.
local TabRow = {}
ns.LogTabRow = TabRow

local Style, State = ns.LogStyle, ns.LogState
local List = ns.LogList
local COLORS, LIST_WIDTH, LIST_TOP = Style.COLORS, Style.LIST_WIDTH, Style.LIST_TOP
local TAB_QUESTS, TAB_AVAILABLE, TAB_DUNGEONS, TAB_LABELS =
    Style.TAB_QUESTS, Style.TAB_AVAILABLE, Style.TAB_DUNGEONS, Style.TAB_LABELS

local TAB_HINT_SIZE = 26 -- the controller's shoulder buttons, as the game's GamepadTabIndicatorsTemplate draws them
-- The tabs fill their strip edge to edge, one picture beside the next: its left and right ends (the window's inner
-- edge), its top, the tabs' height
local ROW = { left = 3, right = LIST_WIDTH + 1, top = 3, tabHeight = LIST_TOP - 3 }
local FLAT_BUTTONS_ROOM = 46 -- with the flat border, its settings and close buttons stand at the row's right end
local FLAT_BACK_ROOM = 76 -- and over the settings and the chronicle, the chronicle's button with them: the way back ends before all three
local PICTURE_FROM = 0.25 -- where in the Group Finder's wide picture a tab's slice starts
local DIMMED = { tint = 0.62, desaturation = 0.45 } -- a tab not open
local ROW_FILL = { 0.05, 0.04, 0.03 }
local COUNT_COLOUR, FULL_COLOUR, NEARLY_FULL_COLOUR = "ffd200", "ff9a7a", "ffb84d" -- the log's size: gold, red, amber

-- What the row shows now, so a drawing changes only what differs: the tabs shown (and placed), whether LB and RB
-- stand at its ends, which tab is lit
local shown = { tabsKey = nil, isPad = false, litTab = nil }
local tabHints -- LB and RB, made the first time a controller is used
local selectTab -- opens a tab, as a click on it does (TabRow.create)
local backButton -- the one way back over the settings and the chronicle, made the first time either is shown

local function createFill(parent, layer, color)
    local fill = parent:CreateTexture(nil, layer)
    fill:SetColorTexture(color[1], color[2], color[3], color[4] or 1)
    return fill
end

---@return string? count A tab's count, in its picture's corner: the quest log's size (amber nearly full, red full),
---the quests the Available tab last listed; none for the Dungeons tab (how many there are tells nothing)
local function composeCount(tabIndex)
    if tabIndex == TAB_QUESTS then
        local count, max, isNearlyFull = ns.Warnings.getLogSize()
        local colour = count >= max and FULL_COLOUR or isNearlyFull and NEARLY_FULL_COLOUR or COUNT_COLOUR
        return string.format("|cff%s%d/%d|r", colour, count, max)
    end
    local shownCount = State.frame.tabCounts[tabIndex]
    if tabIndex == TAB_AVAILABLE and shownCount then
        return string.format("|cff%s%d|r", COUNT_COLOUR, shownCount)
    end
    return nil
end

---@return string text A tab's words: its mark, then its name in the language of the moment
local function composeTabText(tabIndex)
    local mark = tabIndex == TAB_DUNGEONS and ns.Widgets.getDungeonMarkup()
        or string.format("|T%s:14:14:0:0|t", Style.TAB_MARKS[tabIndex])
    return mark .. " " .. ns.L(TAB_LABELS[tabIndex])
end

local function createTab(tabIndex, handleSelect)
    local button = CreateFrame("Button", nil, State.frame)
    button:SetHeight(ROW.tabHeight)
    button.picture = button:CreateTexture(nil, "BORDER")
    button.picture:SetAllPoints(button)
    button.label = ns.Widgets.createFontString(button, "OVERLAY", "GameFontNormal")
    button.label:SetPoint("BOTTOM", button, "BOTTOM", 0, 4)
    button.label:SetWordWrap(false)
    button.label:SetShadowColor(0, 0, 0, 1)
    button.label:SetShadowOffset(1, -1)
    button.count = ns.Widgets.createFontString(button, "OVERLAY", "GameFontNormalSmall")
    button.count:SetPoint("TOPRIGHT", button, "TOPRIGHT", -4, -3)
    local hover = button:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints(button)
    hover:SetColorTexture(1, 1, 1, 0.06)
    button:SetScript("OnClick", function()
        handleSelect(tabIndex)
    end)
    return button
end

---Builds the top over the list: its dark strip (with the rule under it), the tabs, the status line.
---@param handleSelect fun(tabIndex: number) Opens a tab, as a click on it does
function TabRow.create(handleSelect)
    local frame = State.frame
    selectTab = handleSelect
    frame.tabRowFill = createFill(frame, "BORDER", ROW_FILL)
    frame.tabRowFill:SetPoint("TOPLEFT", frame, "TOPLEFT", 3, -3)
    frame.tabRowFill:SetPoint("BOTTOMRIGHT", frame, "TOPLEFT", LIST_WIDTH + 1, -LIST_TOP)
    frame.tabRowRule = createFill(frame, "ARTWORK", COLORS.rule)
    frame.tabRowRule:SetPoint("TOPLEFT", frame, "TOPLEFT", 3, -LIST_TOP)
    frame.tabRowRule:SetPoint("BOTTOMRIGHT", frame, "TOPLEFT", LIST_WIDTH + 1, -LIST_TOP - 1)
    frame.tabs = {}
    frame.tabCounts, frame.tabTexts = {}, {} -- [tab] = the count it last showed, and its words now
    for tabIndex = 1, #TAB_LABELS do
        frame.tabs[tabIndex] = createTab(tabIndex, handleSelect)
    end
    frame.status = ns.Widgets.createFontString(frame, "OVERLAY", "GameFontHighlightSmall")
    frame.status:SetPoint("LEFT", frame, "TOPLEFT", 10, -LIST_TOP / 2)
    frame.status:SetWidth(60)
    frame.status:SetJustifyH("LEFT")
    frame.status:SetWordWrap(false)
end

local function makeTabHint(key)
    local frame = State.frame
    local isMade, hint = pcall(CreateFrame, "Frame", nil, frame, "InputIconTextureFrameTemplate")
    if isMade and type(hint) == "table" and hint.SetInputKey then
        hint:SetInputKey(key)
    else
        -- (no such template in this client: the icon alone)
        hint = CreateFrame("Frame", nil, frame)
        local icon = hint:CreateTexture(nil, "ARTWORK")
        icon:SetAllPoints(hint)
        local iconUtility = type(InputIconTextureSetUtility) == "table"
            and InputIconTextureSetUtility.GetNormalActiveInputIconButtonTexture
        local atlas = iconUtility and iconUtility(key)
        if atlas then
            icon:SetAtlas(atlas)
        end
    end
    hint:SetSize(TAB_HINT_SIZE, TAB_HINT_SIZE)
    hint:SetFrameLevel((frame:GetFrameLevel() or 1) + 5)
    hint:EnableMouse(false)
    return hint
end

---A tab's picture, cut to its shape from the Group Finder's wide art; the row's own dark where the client lacks it.
local function setPicture(button, tabIndex, width)
    local file, texCoords = ns.Widgets.getAtlasSlice(Style.TAB_PICTURES[tabIndex], width, ROW.tabHeight, PICTURE_FROM)
    if file then
        button.picture:SetTexture(file)
        button.picture:SetTexCoord(texCoords[1], texCoords[2], texCoords[3], texCoords[4])
    else
        local color = Style.HEADER_BAR_HIGH
        button.picture:SetColorTexture(color[1], color[2], color[3], 1)
    end
end

---The tabs shown, side by side and as wide as each other; with a controller the row leaves room at its ends for LB
---and RB, with the flat border room at its right for the border's buttons. A tab the window leaves out (Available with
---this addon's quests to pick up switched off, Dungeons where the Spoilers choice keeps them back) goes, and the
---others close up. Placed again only when that changes.
local function placeTabs()
    local frame = State.frame
    local isAvailableShown, isDungeonsShown = List.isAvailableTabShown(), List.isDungeonsTabShown()
    local isFlat = ns.settings.windowBorder == "flat"
    local key = tostring(isAvailableShown) .. tostring(isDungeonsShown) .. tostring(shown.isPad) .. tostring(isFlat)
    if shown.tabsKey == key then
        return
    end
    shown.tabsKey = key
    local shownTabs = {}
    for tabIndex, button in ipairs(frame.tabs) do
        local isShown = (tabIndex ~= TAB_AVAILABLE or isAvailableShown)
            and (tabIndex ~= TAB_DUNGEONS or isDungeonsShown)
        button:SetShown(isShown)
        shownTabs[#shownTabs + 1] = isShown and tabIndex or nil
    end
    local leftEdge = shown.isPad and (TAB_HINT_SIZE + 8) or ROW.left
    local rightEdge = isFlat and (LIST_WIDTH - FLAT_BUTTONS_ROOM)
        or shown.isPad and (LIST_WIDTH - TAB_HINT_SIZE - 8)
        or ROW.right
    local count = math.max(#shownTabs, 1)
    local tabWidth = math.floor((rightEdge - leftEdge) / count)
    for position, tabIndex in ipairs(shownTabs) do
        local button = frame.tabs[tabIndex]
        local left = leftEdge + (position - 1) * tabWidth
        button:ClearAllPoints()
        button:SetPoint("TOPLEFT", frame, "TOPLEFT", left, -ROW.top)
        local width = position == #shownTabs and (rightEdge - left) or tabWidth -- (the last one to the end)
        button:SetWidth(width)
        button.label:SetWidth(width - 6)
        setPicture(button, tabIndex, width)
    end
end

---With a controller, the shoulder buttons at the tab row's two ends: LB steps to the tab before, RB to the next.
---@param isPad boolean A controller is in use, and the tabs are shown
function TabRow.placeHints(isPad)
    local frame = State.frame
    if not (frame and frame.tabs) then
        return
    end
    if isPad and not tabHints then
        tabHints = { makeTabHint("PADLSHOULDER"), makeTabHint("PADRSHOULDER") }
        local middle = -(ROW.top + ROW.tabHeight / 2)
        tabHints[1]:SetPoint("LEFT", frame, "TOPLEFT", 6, middle)
        tabHints[2]:SetPoint("RIGHT", frame, "TOPLEFT", LIST_WIDTH - 4, middle)
        frame.tabHints = tabHints -- (where the window's other parts, and its scenarios, find them)
    end
    if shown.isPad ~= isPad then
        shown.isPad = isPad
        for _, hint in ipairs(tabHints or {}) do
            hint:SetShown(isPad)
        end
        placeTabs()
    end
end

---A tab open or not: the open one in the picture's full colour with white words, the others dimmed and greyed, their
---words gold. No frame round either: the pictures alone, side by side.
local function lightTab(button, isOpen)
    local tint = isOpen and 1 or DIMMED.tint
    button.picture:SetVertexColor(tint, tint, tint)
    if button.picture.SetDesaturation then
        button.picture:SetDesaturation(isOpen and 0 or DIMMED.desaturation)
    end
    ns.Widgets.setColor(button.label, isOpen and COLORS.white or COLORS.gold)
end

---The row as the tab just drawn leaves it: the tabs shown and placed, the open one lit, each named with its count.
---@param tabCount number? The open tab's count, just drawn
function TabRow.update(tabCount)
    local frame, selectedTab = State.frame, State.selectedTab
    TabRow.hideBack()
    ns.WindowBorder.setListWidth(LIST_WIDTH)
    if tabCount then
        frame.tabCounts[selectedTab] = tabCount
    end
    placeTabs()
    local litTab = selectedTab
    local isLitChanged = shown.litTab ~= litTab
    shown.litTab = litTab
    for tabIndex, button in ipairs(frame.tabs) do
        if isLitChanged then
            lightTab(button, tabIndex == litTab)
        end
        local text, count = composeTabText(tabIndex), composeCount(tabIndex) or ""
        local key = text .. "|" .. count
        if frame.tabTexts[tabIndex] ~= key then
            frame.tabTexts[tabIndex] = key
            button.label:SetText(text)
            button.count:SetText(count)
        end
    end
end

---Puts the tabs away (a quest's page over the list's place). The next update shows and places them again: what
---the row last showed is forgotten, or the tabs would stay hidden until something else about them changed.
function TabRow.hide()
    for _, button in ipairs(State.frame.tabs) do
        button:Hide()
    end
    shown.tabsKey = nil
end

---The way back's button, made the first time the settings or the chronicle are shown: the row's dark ground with the
---rule under it, the tab's name at its left and its count at its right.
local function createBack()
    local frame = State.frame
    local button = CreateFrame("Button", nil, frame)
    button:SetPoint("TOPLEFT", frame, "TOPLEFT", ROW.left, -ROW.top)
    button:SetHeight(ROW.tabHeight)
    createFill(button, "BORDER", ROW_FILL):SetAllPoints(button)
    createFill(button, "HIGHLIGHT", { 1, 1, 1, 0.08 }):SetAllPoints(button)
    local rule = createFill(button, "ARTWORK", COLORS.rule)
    rule:SetPoint("TOPLEFT", button, "BOTTOMLEFT", 0, 0)
    rule:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", 0, -1)
    button.label = ns.Widgets.createFontString(button, "OVERLAY", "GameFontNormal")
    button.label:SetPoint("LEFT", button, "LEFT", 8, 0)
    button.label:SetWordWrap(false)
    button.count = ns.Widgets.createFontString(button, "OVERLAY", "GameFontNormalSmall")
    button.count:SetPoint("RIGHT", button, "RIGHT", -8, 0)
    button:SetScript("OnClick", function()
        selectTab(State.selectedTab)
    end)
    backButton = button
    frame.sectionsBack = button -- (where the window's scenarios find it)
    return button
end

---The row as one way back, over the settings' sections or the chronicle's chapters: the tab left for them, a click
---going back to it. The tabs themselves are put away (three of them are wider than the sections).
---@param width number The sections' side, which the button spans
function TabRow.showBack(width)
    TabRow.hide()
    local button = backButton or createBack()
    local tabIndex = State.selectedTab
    -- (with the flat border, its buttons stand at the row's right end, here as over the tabs)
    local isFlat = ns.settings.windowBorder == "flat"
    ns.WindowBorder.setListWidth(width)
    local key = table.concat({ width, tostring(isFlat), ns.L(TAB_LABELS[tabIndex]), composeCount(tabIndex) or "" }, "|")
    if shown.backKey ~= key then
        shown.backKey = key
        button:SetWidth(width - ROW.left + 1 - (isFlat and FLAT_BACK_ROOM or 0))
        button.label:SetText(Style.BACK_ARROW_MARKUP .. ns.L(TAB_LABELS[tabIndex]))
        button.count:SetText(composeCount(tabIndex) or "")
    end
    button:Show()
end

---Puts the way back away: the tabs are the row again.
function TabRow.hideBack()
    if backButton and backButton:IsShown() then
        backButton:Hide()
    end
end
