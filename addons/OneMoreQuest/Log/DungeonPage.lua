local _, ns = ...

-- The quest log window: a dungeon's page on the Dungeons tab, a plan for its runs (ns.DungeonRuns). Its levels and way
-- in, how far through it the character is, the runs at a glance; then each run on a rail: a checklist before going in,
-- what to do inside, where to hand in after (the first open, the rest folded to a line); the party on the first run;
-- what every run left gives; what has to wait; what is done.
local Log = ns.Log
local Style, State, Actions = ns.LogStyle, ns.LogState, ns.LogActions
local QuestPage, DungeonPage = ns.LogQuestPage, ns.LogDungeonPage
local COLORS, DOT, PADDING = Style.COLORS, Style.DOT, Style.PADDING
local DONE_ICON = Style.READY_ICON -- the game's green check
local ICONS = "Interface\\Icons\\"
local PLAIN_TEXTURE = "Interface\\Buttons\\WHITE8X8" -- a flat colour, tinted, drawn as a picture
local GROUP_SIZE = 5

-- The rail of a run: its line, its phases' marks on it, the steps beside it
-- The party's panel: the dark wood the run at a glance has, so class colours read
local PANEL =
    { edge = { 0, 0, 0 }, rim = { 0.42, 0.33, 0.2 }, fill = { 0.1, 0.08, 0.055 }, label = { 0.85, 0.81, 0.66 } }
---@return table? place The dungeon's way in, as the map and the Show entrance button take a place
function DungeonPage.getEntrancePlace(dungeon)
    local entrance = dungeon.entrances and dungeon.entrances[1]
    if not entrance then
        return nil
    end
    return {
        zoneId = entrance.zoneId,
        x = entrance.x,
        y = entrance.y,
        groupZoneId = dungeon.areaId,
        mapZoneId = ns.Database.getParentZoneId(entrance.zoneId) or entrance.zoneId,
        dungeonName = dungeon.name,
        dungeonZoneId = dungeon.areaId,
    }
end

---The dungeon's levels, each number in its own difficulty colour (Widgets.formatLevels). A dungeon that is all done
---says it plainly, in the row's muted colour.
function DungeonPage.composeLevels(row)
    if not row.minLevel then
        return nil
    end
    if row.isDone then
        local hasRange = row.maxLevel and row.maxLevel ~= row.minLevel
        return hasRange and ns.L("levels %d-%d", row.minLevel, row.maxLevel) or ns.L("level %d", row.minLevel)
    end
    return ns.Widgets.formatLevels(row.minLevel, row.maxLevel)
end

---A quest of the dungeon: one in the log opens there; the others open their page here.
function DungeonPage.openQuest(questId)
    if ns.QuestState.isInLog(questId) then
        Log.showQuestAnywhere(questId)
        return
    end
    Actions.selectQuest(questId)
end

local function shareQuest(questId)
    Log.shareQuest(questId)
end

---Turns the map to the dungeon's way in, as the page's Show entrance button does.
local function showEntrance(place)
    Actions.showPlaceOnMap(place.mapZoneId or place.groupZoneId, place)
end

---@return string text Text in a colour, for a line that mixes colours
local function colorText(text, color)
    return string.format("|cff%02x%02x%02x%s|r", color[1] * 255, color[2] * 255, color[3] * 255, text)
end

---@return number? percent How much of the character's current level the experience would fill
local function getLevelShare(experience)
    local levelMax = UnitXPMax and UnitXPMax("player") or 0
    if levelMax > 0 and experience > 0 then
        return math.floor(experience / levelMax * 100 + 0.5)
    end
    return nil
end

---The runs at a glance, on the dark wood the chronicle's At a glance uses: what every run left gives, how many runs
---that takes, and how far through the dungeon's quests the character is.
---@return number y Below the strip
local function addGlance(y, run, plan, rewards)
    local levelShare = getLevelShare(rewards.experience)
    local totalCount = run.doneCount + #run.inLog + #run.pickUp + #run.foundInside + #run.behindLeadIn + #run.notYet
    local formatNumber = ns.ChroniclePage.formatNumber
    return ns.ChroniclePage.addRewardStrip(State.detail, y, {
        {
            label = ns.L("Experience left"),
            value = rewards.experience > 0 and formatNumber(rewards.experience) or "-",
            icon = ICONS .. "XP_Icon",
            note = ns.L("From every run still to make here, at your level"),
        },
        {
            label = ns.L("Of your level"),
            value = levelShare and (levelShare .. "%") or "-",
            icon = ICONS .. "Spell_Holy_SealOfWisdom",
            note = ns.L("How much of your current level the experience left would fill"),
        },
        {
            label = ns.L("Runs"),
            value = tostring(#plan.runs),
            icon = ICONS .. "Ability_Rogue_Sprint",
            note = ns.L("A quest whose hand-in is outside opens the next steps of its chain on another run"),
        },
        {
            label = ns.L("Quests done"),
            value = ns.L("%d of %d", run.doneCount, totalCount),
            icon = ICONS .. "INV_Scroll_03",
            note = ns.L("The dungeon's quests you can have, lead-ins left out"),
        },
    }, 2) -- two to a row: the page is narrower than the chronicle's
end

---A line of small text under a fold, quieter than the steps.
---@return number y Below it
local function addNote(y, text, left)
    left = left or PADDING + 17
    local width = State.detail.width - PADDING - left
    return y
        + State.detail:addText(
            text,
            left,
            y,
            { font = "GameFontHighlightSmall", color = COLORS.softInk, width = width }
        )
        + 4
end

-- A run's quests as cards in the game's own art: the newer quest log's gold frame, the quest's mark large at its left
-- (as the map and the quest log draw it), and behind the words a picture of where its work is (the Group Finder's: a dungeon's hall for a
-- quest worked inside, the open road for one outside), darkened where the words lie so the level colours read as on
-- the game's dark lists. Its storyline unfolds inside the frame, under the frame's filigree.
local CARD = {
    gap = 8,
    frame = Style.GOLD_FRAME,
    filigree = { atlas = "questlog-frame-filigree", width = 48, height = 19, overhang = 12 },
    inset = 4, -- the dark and the picture, in from the frame's outer edge
    pad = 12, -- the words, in from the frame's outer edge
    badge = { size = 30, mark = 26 }, -- the quest's mark at the card's left: its room, and its size
    textGap = 7,
    toggle = 66, -- the chain and chevron's room at the card's right, a gap before them
    chain = { size = 16, chevron = 13, gap = 10 }, -- the chain sign: the chain, the chevron, between them
    lineGap = 4, -- between the title and the line under it
    lineSpacing = 2, -- between that line's own lines
    fill = { 0.05, 0.04, 0.03 },
    pictures = { inside = "groupfinder-button-dungeons", outside = "groupfinder-button-questing" },
    pictureShare = 0.62, -- how much of the card's width the picture takes, at its right
    pictureFrom = 0.25, -- where in the Group Finder's wide picture the slice starts
    rule = { 0.79, 0.71, 0.54, 0.25 },
    ruleGap = 7, -- above and below the rule over a card's storyline
}
-- The storyline's list under a card: a line a step, its number, mark, title, and its route in small at the right;
-- steps done side by side held by a gold bracket
local STEPS = {
    row = 16,
    number = 20,
    mark = 13,
    bracket = Style.SELECTED_EDGE,
    doneInk = { 0.62, 0.6, 0.55 },
}
-- The line under a quest's route: how far along in green, then who gives it, what it needs and whom it goes to in tan
local TREE_INK = { outside = COLORS.tan, quiet = COLORS.grey, state = COLORS.green, optional = { 0.6, 0.78, 1 } }
-- A quest's route under its title: a chip for each stop (its mark and its place: lilac "Inside", or its zone in tan),
-- joined by "›"; where every stop is in one place, that said in words. A storyline's step has the same in small: the
-- marks alone, or "inside".
local ROUTE = {
    height = 19,
    icon = 13,
    pad = 6, -- the mark in from the pill's round end, and the words from the other
    wordGap = 4, -- between the mark and the words
    textTop = 4, -- the words, down from the chip's top
    above = 7, -- the route, under the line above it
    arrow = { size = 11, room = 14 }, -- the gold chevron between two chips
    lineGap = 4,
    mini = 11, -- a step's chips: one mark each
    looks = {
        inside = {
            pill = { fill = { 0.59, 0.43, 0.82 }, fillAlpha = 0.32, edge = { 0.75, 0.59, 1 }, edgeAlpha = 0.75 },
            ink = { 0.94, 0.89, 1 },
        },
        outside = {
            pill = { fill = { 0.79, 0.71, 0.54 }, fillAlpha = 0.12, edge = { 0.79, 0.71, 0.54 }, edgeAlpha = 0.6 },
            ink = { 0.96, 0.92, 0.82 },
        },
    },
    -- The work's mark: the game's own cursor for it, the addon's glyph where the client lacks it
    glyphs = {
        loot = { atlas = "crosshair_lootall_32", glyph = "GlyphLoot" },
        kill = { atlas = "crosshair_attack_32", glyph = "GlyphKill" },
        use = { atlas = "crosshair_interact_32", glyph = "GlyphUse" },
    },
}
local STATE_WORDS = { log = "In your log", ready = "Ready to turn in" }

---@return table? step The step of a quest's path of that kind ("giver", "work", "finisher")
local function findPathStep(path, kind)
    for _, step in ipairs(path) do
        if step.kind == kind then
            return step
        end
    end
    return nil
end

---@return string text The line under a quest's route, short: how far along, "Optional" for one the journal marks not
---needed, who gives it, what it needs, whom it goes
---to when someone else; then, for a lead-in, the dungeon's quest it leads to; how many steps of the same name it is,
---or which quest it comes after. Where each is, the
---route above says.
local function composeNodeLine(node)
    local parts = {}
    if STATE_WORDS[node.state] then
        parts[#parts + 1] = colorText(ns.L(STATE_WORDS[node.state]), TREE_INK.state)
    elseif node.state == "later" and node.steps then
        local leftCount = #node.steps - node.doneStepCount -- (the quest itself among them)
        parts[#parts + 1] = colorText(ns.Lp(leftCount, "%d step to go", "%d steps to go"), TREE_INK.state)
    end
    if node.isOptional then
        parts[#parts + 1] = colorText(ns.L("Optional"), TREE_INK.optional)
    end
    local giver = node.giver
    if giver then
        parts[#parts + 1] = ns.L(giver.isItem and "Starts from %s" or "From %s", giver.name)
    end
    local work, finisher = findPathStep(node.path, "work"), findPathStep(node.path, "finisher")
    if work then
        parts[#parts + 1] = work.text
    end
    if finisher and not (giver and finisher.text == giver.name) then
        parts[#parts + 1] = ns.L("To %s", finisher.text)
    end
    if node.leadsToTitle then
        parts[#parts + 1] = colorText(ns.L("Leads to %s", node.leadsToTitle), TREE_INK.quiet)
    end
    if (node.stepCount or 1) > 1 then
        parts[#parts + 1] = colorText(ns.Lp(node.stepCount, "%d step", "%d steps"), TREE_INK.quiet)
    end
    if node.afterTitle then
        parts[#parts + 1] = colorText(ns.L("After %s", node.afterTitle), TREE_INK.quiet)
    end
    return table.concat(parts, DOT)
end

local function showGiverPlace(place)
    Actions.showPlaceOnMap(place.mapZoneId or place.groupZoneId, place)
end

-- Which cards' storylines are shown, and which show their done steps too, where the reader changed it: [questId] = true
-- or false; a card not named here shows its storyline when steps are left before it
local chainShown, doneShown = {}, {}

---@return boolean isShown The card's storyline is unfolded: as the reader left it, else when steps are left before it
local function isChainShown(node)
    if chainShown[node.questId] ~= nil then
        return chainShown[node.questId]
    end
    return node.state == "later"
end

local function toggleChain(node)
    chainShown[node.questId] = not isChainShown(node)
    Log.refresh()
end

local function toggleDoneSteps(questId)
    doneShown[questId] = not doneShown[questId]
    Log.refresh()
end

---A quest's mark as the map and the lists draw it (in the colour chosen for its kind): the ! to pick up, greyed for one
---that comes later; the ? to hand in; for one in the log not done yet, its coin as the quest log shows it, filling
---with its progress.
---@param state string "open", "later", "ready" or "log"
local function addQuestMark(x, y, size, questId, state, level)
    if state == "log" then
        State.detail:addMark(x, y, size, {
            kind = "objective",
            questId = questId,
            glyph = ns.MapMarks.getQuestGlyph(questId),
            progress = ns.MapMarks.getProgress(ns.QuestState.getQuest(questId)),
            isFocused = false,
            lines = {},
        })
        return
    end
    local isTurnIn = state == "ready"
    local icon = State.detail:addIcon(x, y, size, Style.GIVER_ICON, nil, level)
    local colour = ns.MapMarks.getQuestIconColour(questId, false, isTurnIn)
    ns.MapMarks.dressQuestIcon(icon, colour, isTurnIn, state == "later")
end

local function showQuestPageTooltip(button)
    GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
    GameTooltip:SetText(ns.L("Open the quest's page"), 1, 1, 1)
    GameTooltip:Show()
end

---The quest's mark, large, at the card's left, on its own (no frame round it); a button: a click opens the quest's
---page.
local function addBadge(left, top, node)
    local badge = CARD.badge
    local inset = (badge.size - badge.mark) / 2
    addQuestMark(left + inset, top + inset, badge.mark, node.questId, node.state, 4)
    local button = State.detail:addButton(
        left,
        top,
        badge.size,
        badge.size,
        DungeonPage.openQuest,
        node.questId,
        showQuestPageTooltip
    )
    button:SetFrameLevel((button:GetFrameLevel() or 1) + 2) -- (over the card's own button)
end

---At a card's top right, for one with a storyline: the chain, and a chevron that says whether it is unfolded (a click
---anywhere on the card does it).
local function addChainSign(right, top, node)
    local isOpen, sign = isChainShown(node), CARD.chain
    local chevronLeft = right - sign.chevron
    State.detail:addIcon(
        chevronLeft,
        top + math.floor((sign.size - sign.chevron) / 2),
        sign.chevron,
        Style.MEDIA .. (isOpen and "ChevronDown" or "ChevronRight"),
        COLORS.gold,
        4
    )
    local chainColor = isOpen and COLORS.gold or COLORS.tan
    State.detail:addIcon(chevronLeft - sign.gap - sign.size, top, sign.size, Style.CHAIN_ICON, chainColor, 4)
end

---@return string? place Where every stop of a route is, when they are all in one place: "inside", or the zone's name
local function getSamePlace(route)
    local first = route[1]
    local place = first and (first.isInside and "inside" or first.zoneName)
    for _, stop in ipairs(route) do
        if (stop.isInside and "inside" or stop.zoneName) ~= place then
            return nil
        end
    end
    return place
end

---A stop's mark: the quest's ! to take it, ? to hand it in (in its kind's colour, as the map draws them), the game's
---cursor for the work.
local function addStopMark(x, y, size, stop, questId, level)
    if stop.kind ~= "work" then
        addQuestMark(x, y, size, questId, stop.kind == "take" and "open" or "ready", level)
        return
    end
    local glyph = ROUTE.glyphs[stop.glyph] or ROUTE.glyphs.use
    if ns.LogList.hasGameArt(glyph.atlas) then
        State.detail:addImage(x, y, size, size, { atlas = glyph.atlas }, nil, nil, level)
    else
        State.detail:addIcon(x, y, size, Style.MEDIA .. glyph.glyph, COLORS.tan, level)
    end
end

---A chip's back: a rounded pill, its faint fill and its outline in the colour of its place.
local function addChipBack(x, y, width, height, isInside)
    State.detail:addPill(x, y, width, height, ROUTE.looks[isInside and "inside" or "outside"].pill, 3)
end

---@return table[] chips Each stop's chip, its words written (where the route will put them) and measured
local function writeChipWords(route, x, y)
    local chips = {}
    for index, stop in ipairs(route) do
        local key = stop.isInside and "inside" or "outside"
        local word = stop.isInside and ns.L("Inside") or stop.zoneName or ns.L("Not known")
        local _, textWidth, text = State.detail:addText(word, x, y, {
            font = "GameFontHighlightSmall",
            color = ROUTE.looks[key].ink,
            isSingleLine = true,
        })
        chips[index] = { stop = stop, text = text, textWidth = type(textWidth) == "number" and textWidth or #word * 6 }
    end
    return chips
end

---@return number width A chip's width: its mark, and its words when it keeps them
local function getChipWidth(chip)
    local wordsWidth = chip.text and (ROUTE.wordGap + chip.textWidth) or 0
    return ROUTE.pad + ROUTE.icon + wordsWidth + ROUTE.pad
end

---@return number width The whole route on one line, chevrons between
local function getRouteWidth(chips)
    local width = (#chips - 1) * ROUTE.arrow.room
    for _, chip in ipairs(chips) do
        width = width + getChipWidth(chip)
    end
    return width
end

---Where the route does not fit on one line, a stop in a zone already named keeps its mark alone ("! Thunder Bluff ›
---Inside › ?"): the reader knows where it is.
local function shortenRepeats(chips)
    local named = {}
    for _, chip in ipairs(chips) do
        local zoneName = not chip.stop.isInside and chip.stop.zoneName
        if zoneName and named[zoneName] and chip.text then
            chip.text:SetText("")
            chip.text = nil
        end
        if zoneName then
            named[zoneName] = true
        end
    end
end

---One chip, after the chevron that leads to it (none for the first), at x, y.
---@return number x After it
local function placeChip(x, y, chip, questId, hasArrow)
    local arrow = ROUTE.arrow
    if hasArrow then
        State.detail:addIcon(
            x + math.floor((arrow.room - arrow.size) / 2),
            y + math.floor((ROUTE.height - arrow.size) / 2),
            arrow.size,
            Style.MEDIA .. "ChevronRight",
            COLORS.gold,
            4
        )
        x = x + arrow.room
    end
    local width = getChipWidth(chip)
    if chip.text then
        local textLeft = x + ROUTE.pad + ROUTE.icon + ROUTE.wordGap
        ns.Widgets.place(chip.text, "TOPLEFT", State.detail.content, "TOPLEFT", textLeft, -(y + ROUTE.textTop))
    end
    addChipBack(x, y, width, ROUTE.height, chip.stop.isInside)
    addStopMark(x + ROUTE.pad, y + math.floor((ROUTE.height - ROUTE.icon) / 2), ROUTE.icon, chip.stop, questId, 4)
    return x + width
end

-- What each stop is, in a chip's tooltip
local STOP_WORDS = { take = "Pick it up", work = "Do its work", hand = "Hand it in" }

---A chip's tooltip: its place in full ("Inside the dungeon", "Riverglades"), and what is done there.
local function showChipTooltip(button, data)
    local stop = data.stop
    local placeText = stop.isInside and ns.L("Inside the dungeon") or stop.zoneName or ns.L("Not known")
    local look = ROUTE.looks[stop.isInside and "inside" or "outside"].ink
    GameTooltip:SetOwner(button, "ANCHOR_TOP")
    GameTooltip:SetText(placeText, look[1], look[2], look[3])
    GameTooltip:AddLine(ns.L(STOP_WORDS[stop.kind]), 1, 1, 1)
    if data.place then
        GameTooltip:AddLine(ns.L("Click to see it on the map"), COLORS.tan[1], COLORS.tan[2], COLORS.tan[3])
    end
    GameTooltip:Show()
end

local function showChipPlace(data)
    if data.place then
        showGiverPlace(data.place)
    end
end

---@return string text Where a quest is done all in one place, in words: "All inside the dungeon", "All in Badlands"
local function composeSamePlace(place)
    return place == "inside" and ns.L("All inside the dungeon") or ns.L("All in %s", place)
end

---The route under a quest's title: a chip for each stop joined by gold chevrons, or where they are all in one place,
---that said. Too long for one line, it shortens the zones named twice, then goes on to the next line (a chevron with
---the chip it leads to). A click on where it is taken shows the giver on the map.
---@return number y Below it
local function addRoute(y, node, left, width)
    local route = node.route or {}
    if #route == 0 then
        return y
    end
    y = y + ROUTE.above
    local samePlace = getSamePlace(route)
    if samePlace then
        local look = ROUTE.looks[samePlace == "inside" and "inside" or "outside"]
        return y
            + State.detail:addText(composeSamePlace(samePlace), left, y, {
                font = "GameFontHighlightSmall",
                color = look.ink,
                width = width,
                isSingleLine = true,
            })
    end
    local chips = writeChipWords(route, left, y)
    if getRouteWidth(chips) > width then
        shortenRepeats(chips)
    end
    local x, lineTop = left, y
    for index, chip in ipairs(chips) do
        local needed = (index > 1 and ROUTE.arrow.room or 0) + getChipWidth(chip)
        if x + needed > left + width and x > left then
            x, lineTop = left, lineTop + ROUTE.height + ROUTE.lineGap -- (no room on this line: on the next)
        end
        local before = x + (index > 1 and ROUTE.arrow.room or 0)
        x = placeChip(x, lineTop, chip, node.questId, index > 1)
        -- Pointed at, a chip says its stop and its place in full (a shortened one has only its mark); a click on where
        -- it is taken shows the giver on the map
        local place = chip.stop.kind == "take" and not chip.stop.isInside and node.giver and node.giver.place
        local data = { stop = chip.stop, place = place or nil }
        local button =
            State.detail:addButton(before, lineTop, x - before, ROUTE.height, showChipPlace, data, showChipTooltip)
        button:SetFrameLevel((button:GetFrameLevel() or 1) + 2) -- (over the card's own button)
    end
    return lineTop + ROUTE.height
end

---@return boolean isShown A storyline step's route is worth its room: the step is still to do, not the card's own quest
---(its route is the card's), and some part of it is inside the dungeon
local function isStepRouteShown(step)
    if step.state == "done" or step.isSelf then
        return false
    end
    for _, stop in ipairs(step.route or {}) do
        if stop.isInside then
            return true
        end
    end
    return false
end

---A storyline step's route in small, its right edge at right: the marks alone on their place's colour, or "inside".
---@return number width What it took
local function addStepRoute(right, y, step)
    local route = step.route or {}
    local samePlace = getSamePlace(route)
    if samePlace == "inside" then
        local _, width = State.detail:addText(ns.L("inside"), right - 60, y + 2, {
            font = "GameFontHighlightSmall",
            color = ROUTE.looks.inside.ink,
            width = 60,
            justify = "RIGHT",
            isSingleLine = true,
        })
        return math.min(type(width) == "number" and width or 40, 60)
    end
    local size = ROUTE.mini + 2
    local x = right - #route * (size + 1)
    for _, stop in ipairs(route) do
        addChipBack(x, y + 1, size, size, stop.isInside)
        addStopMark(x + 1, y + 2, ROUTE.mini, stop, step.questId, 4)
        x = x + size + 1
    end
    return #route * (size + 1)
end

---@return number y Below the card's words: its title in its level's colour and the short line under it beside the
---badge, then its route across the card under both
local function addCardWords(top, node, left, width)
    local textLeft = left + CARD.pad + CARD.badge.size + CARD.textGap
    local lineWidth = left + width - CARD.pad - textLeft
    local y = top
        + CARD.pad
        - 2
        + State.detail:addText(string.format("[%d] %s", node.level, node.title), textLeft, top + CARD.pad - 2, {
            font = "GameFontNormal",
            color = ns.Widgets.getDifficultyColor(node.level),
            width = lineWidth - (node.steps and CARD.toggle or 0),
            isSingleLine = true,
        })
    local line = composeNodeLine(node)
    if line ~= "" then
        y = y
            + CARD.lineGap
            + State.detail:addText(line, textLeft, y + CARD.lineGap, {
                font = "GameFontHighlightSmall",
                color = TREE_INK.outside,
                width = lineWidth,
                spacing = CARD.lineSpacing,
            })
    end
    -- The route under the badge too, the card's whole width: room for its chips on one line
    y = math.max(y, top + CARD.pad - 2 + CARD.badge.size)
    local routeLeft = left + CARD.pad
    return addRoute(y, node, routeLeft, left + width - CARD.pad - routeLeft) + 2
end

---@return boolean isInside The quest's work (or its giver) is inside the dungeon: its card shows the dungeon's hall
local function isWorkInside(node)
    local work = findPathStep(node.path, "work")
    return (work ~= nil and work.isInside) or (node.giver ~= nil and node.giver.isInside) or false
end

---The card's back: the dark, the picture of where its work is at the right of its words (faded into the dark where
---they lie), the gold frame round it all, and the filigree on top of a card whose storyline is open.
local function addCardBack(card)
    local left, width, inset = PADDING, State.detail.width - 2 * PADDING, CARD.inset
    local top, bottom = card.top, card.bottom
    State.detail:addRect(left + inset, top + inset, width - 2 * inset, bottom - top - 2 * inset, CARD.fill, 1)
    local pictureWidth = math.floor((width - 2 * inset) * CARD.pictureShare)
    local pictureLeft = left + width - inset - pictureWidth
    local pictureHeight = (card.isOpen and card.headBottom or bottom - inset) - top - inset
    local picture = card.isInside and CARD.pictures.inside or CARD.pictures.outside
    if
        State.detail:addAtlasSlice(
            pictureLeft,
            top + inset,
            pictureWidth,
            pictureHeight,
            picture,
            CARD.pictureFrom,
            nil,
            0
        )
    then
        State.detail:addFade(pictureLeft, top + inset, pictureWidth, pictureHeight, CARD.fill, 1, 0.3, 1)
    end
    State.detail:addNineSliceFrame(left, top, width, bottom - top, CARD.frame.atlas, CARD.frame, 2)
    if card.isOpen then
        local filigree = CARD.filigree
        State.detail:addImage(
            left + math.floor((width - filigree.width) / 2),
            top - filigree.overhang,
            filigree.width,
            filigree.height,
            { atlas = filigree.atlas },
            nil,
            nil,
            3
        )
    end
end

---A card's storyline inside its frame, as DungeonJournal numbers it, under a faint rule: the done steps folded to a
---line, then each step still to do, the card's quest last.
---@return number y Below it
local addCardSteps

---One quest of the run as a card: its mark, its words, the picture of where its work is. A
---click on a card with a storyline unfolds it inside the card (or folds it); on one without, it opens the quest's
---page, which the badge always does.
---@return number y Below the card
local function addCard(y, node)
    local left, width = PADDING, State.detail.width - 2 * PADDING
    local card = { top = y, isOpen = node.steps ~= nil and isChainShown(node), isInside = isWorkInside(node) }
    card.headBottom = addCardWords(card.top, node, left, width)
    card.bottom = (card.isOpen and addCardSteps(card.headBottom, node, left, width) or card.headBottom) + CARD.pad - 4
    addCardBack(card)
    local headHeight = card.headBottom - card.top
    if node.steps then
        State.detail:addButton(left, card.top, width, headHeight, toggleChain, node)
        addChainSign(left + width - CARD.pad, card.top + CARD.pad - 3, node)
    else
        State.detail:addButton(left, card.top, width, headHeight, DungeonPage.openQuest, node.questId)
    end
    addBadge(left + CARD.pad, card.top + CARD.pad - 2, node)
    return card.bottom
end

---The quest log's tick for something done, its top left at x, y (the game's green check where the client lacks it).
---@param width number Across; the tick is a little less tall
local function addDoneTick(x, y, width, level)
    if ns.LogList.hasGameArt("questlog-icon-checkmark-yellow") then
        State.detail:addImage(x, y, width, math.floor(width * 11 / 13), ns.LogList.READY_CHECK, nil, nil, level)
    else
        State.detail:addIcon(x, y - 1, width - 1, Style.READY_ICON, nil, level)
    end
end

-- A quest done, as a quiet card: the tick where its mark would be, its title in grey; who gives it under the title on
-- a finished dungeon's page
local DONE_CARD = { pad = 8, tick = 18, ink = { 0.66, 0.64, 0.6 }, giverInk = { 0.55, 0.52, 0.46 } }

---@param quest { questId: number, title: string, level: number, giverName: string? }
---@param isGiverShown boolean? Who gave it, under its title
---@return number y Below the card
local function addDoneCard(y, quest, isGiverShown)
    local left, width = PADDING, State.detail.width - 2 * PADDING
    local textLeft = left + CARD.pad + CARD.badge.size + CARD.textGap
    local textTop = y + DONE_CARD.pad
    local textY = textTop
        + State.detail:addText(string.format("[%d] %s", quest.level, quest.title), textLeft, textTop, {
            font = "GameFontNormal",
            color = DONE_CARD.ink,
            width = left + width - CARD.pad - textLeft,
            isSingleLine = true,
        })
    if isGiverShown and quest.giverName then
        textY = textY
            + 1
            + State.detail:addText(ns.L("From %s", quest.giverName), textLeft, textY + 1, {
                font = "GameFontHighlightSmall",
                color = DONE_CARD.giverInk,
                width = left + width - CARD.pad - textLeft,
                isSingleLine = true,
            })
    end
    local bottom = textY + DONE_CARD.pad
    local inset = CARD.inset
    State.detail:addRect(left + inset, y + inset, width - 2 * inset, bottom - y - 2 * inset, CARD.fill, 1)
    State.detail:addNineSliceFrame(left, y, width, bottom - y, CARD.frame.atlas, CARD.frame, 2)
    local tickLeft = left + CARD.pad + math.floor((CARD.badge.size - DONE_CARD.tick) / 2)
    addDoneTick(tickLeft, math.floor((y + bottom) / 2 - DONE_CARD.tick * 11 / 26), DONE_CARD.tick, 4)
    return bottom -- (no click: a quest done has nothing to do, and opening it would leave the dungeon's page)
end

---A storyline's step: its number, its mark, its title in its level's colour (greyed when done), and its route in small
---where some of it is inside.
---@return number y Below it
local function addStepRow(y, step, left, width)
    local isDone = step.state == "done"
    State.detail:addText(step.number .. ".", left, y + 1, {
        font = "GameFontHighlightSmall",
        color = COLORS.tan,
        width = STEPS.number,
        justify = "RIGHT",
        isSingleLine = true,
    })
    local markLeft = left + STEPS.number + 4
    if isDone then
        addDoneTick(markLeft, y + 2, 13, 5)
    else
        addQuestMark(markLeft, y + 1, STEPS.mark, step.questId, step.state, 5)
    end
    local titleLeft = markLeft + STEPS.mark + 4
    local routeWidth = isStepRouteShown(step) and addStepRoute(left + width, y, step) + 6 or 0
    State.detail:addText(string.format("[%d] %s", step.level, step.title), titleLeft, y + 1, {
        font = "GameFontHighlightSmall",
        color = isDone and STEPS.doneInk or ns.Widgets.getDifficultyColor(step.level),
        width = left + width - titleLeft - routeWidth,
        isSingleLine = true,
    })
    if not isDone then
        State.detail:addButton(left - 2, y, width + 4, STEPS.row, DungeonPage.openQuest, step.questId)
    end
    return y + STEPS.row
end

---The line the done steps fold into: a tick, how many, and a click that shows them (or folds them again).
---@return number y Below it
local function addDoneLine(y, node, left, width)
    local isShown = doneShown[node.questId] == true
    addDoneTick(left + 4, y + 3, 13, 5)
    State.detail:addText(
        ns.Lp(node.doneStepCount, "%d step done", "%d steps done"),
        left + 22,
        y + 2,
        { font = "GameFontHighlightSmall", color = STEPS.doneInk, width = width - 80, isSingleLine = true }
    )
    State.detail:addText(ns.L(isShown and "Hide" or "Show"), left + width - 60, y + 2, {
        font = "GameFontNormalSmall",
        color = COLORS.gold,
        width = 56,
        justify = "RIGHT",
        isSingleLine = true,
    })
    State.detail:addButton(left - 2, y, width + 4, STEPS.row + 2, toggleDoneSteps, node.questId)
    return y + STEPS.row + 2
end

---@return boolean isSideBySide The step and the one after it are both still to do, for the same quest: done in either
---order, side by side
local function isSideBySide(step, nextStep)
    return nextStep ~= nil
        and step.state ~= "done"
        and nextStep.state ~= "done"
        and step.neededBy ~= nil
        and step.neededBy == nextStep.neededBy
end

---The steps still to do (and the done ones, when shown), steps side by side held by a gold bracket on the left.
---@return number y Below them
local function addStepRows(y, node, left, width)
    local isDoneShown = doneShown[node.questId] == true
    local bracketTop
    for index, step in ipairs(node.steps) do
        if step.state ~= "done" or isDoneShown then
            local nextStep = node.steps[index + 1]
            bracketTop = bracketTop or (isSideBySide(step, nextStep) and y) or nil
            y = addStepRow(y, step, left, width)
            if bracketTop and not isSideBySide(step, nextStep) then
                State.detail:addRect(left - 3, bracketTop + 1, 2, y - bracketTop - 2, STEPS.bracket, 6)
                bracketTop = nil
            end
        end
    end
    return y
end

addCardSteps = function(y, node, left, width)
    local rowLeft, rowWidth = left + CARD.pad + 4, width - 2 * CARD.pad - 4
    y = y + CARD.ruleGap -- (room above the rule, under the route)
    State.detail:addRect(left + CARD.pad, y, width - 2 * CARD.pad, 1, CARD.rule, 6)
    y = y + 1 + CARD.ruleGap
    if node.doneStepCount > 0 then
        y = addDoneLine(y, node, rowLeft, rowWidth)
    end
    return addStepRows(y, node, rowLeft, rowWidth) + 2
end

---@param nodes table[] Filled: the run's quests in the tree's order, each before the ones it opens
local function flattenTree(tree, nodes)
    for _, node in ipairs(tree) do
        nodes[#nodes + 1] = node
        flattenTree(node.children, nodes)
    end
    return nodes
end

---The run's quests as cards, each with its storyline when it is unfolded.
---@return number y Below them
local function addCards(y, trip)
    for _, node in ipairs(flattenTree(trip.tree, {})) do
        if node.steps and isChainShown(node) then
            y = y + CARD.filigree.overhang -- (room for the filigree over an open card)
        end
        y = addCard(y, node) + CARD.gap
    end
    return y + 4
end

---The run's own checks, two to a line: the player's level, the group; each Forever's checkbox, ticked when it holds.
---@return number y Below them
local function addRunChecks(y, trip)
    local checks = {}
    for _, step in ipairs(trip.checklist) do
        if not step.questId or step.isShare then
            checks[#checks + 1] = step
        end
    end
    local columnWidth = (State.detail.width - 2 * PADDING) / 2
    for index, step in ipairs(checks) do
        local x = PADDING + ((index - 1) % 2) * columnWidth
        local rowY = y + math.floor((index - 1) / 2) * 18
        State.detail:addIcon(x - 2, rowY - 2, 16, QuestPage.CHECKBOX_IMAGE)
        if step.isDone then
            State.detail:addIcon(x - 2, rowY - 2, 16, QuestPage.CHECKBOX_TICK, nil, 1)
        end
        State.detail:addText(step.text, x + 17, rowY, {
            font = "GameFontHighlightSmall",
            color = step.isDone and COLORS.softInk or COLORS.ink,
            width = columnWidth - 20,
            isSingleLine = true,
        })
        if step.questId then
            State.detail:addButton(x - 3, rowY - 3, columnWidth - 4, 18, shareQuest, step.questId)
        end
    end
    return y + math.ceil(#checks / 2) * 18 + 4
end

---@return string summary A folded run in a line: its quests' titles
local function composeRunSummary(trip)
    local titles = {}
    for _, node in ipairs(trip.nodes) do
        titles[#titles + 1] = node.title
    end
    return table.concat(titles, ", ")
end

---@return string? note A run's fold's note: its quests done (the first run's), and how much of its checklist is ready
local function composeRunNote(trip, doneQuests)
    local parts = {}
    if #doneQuests > 0 then
        parts[#parts + 1] = ns.Lp(#doneQuests, "%d done", "%d done")
    end
    if #trip.checklist > 0 then
        parts[#parts + 1] = ns.L("%d of %d ready", trip.readyCount, #trip.checklist)
    end
    return #parts > 0 and table.concat(parts, DOT) or nil
end

---The quests done, each as a quiet card, before the run's quests still to do: the run keeps the dungeon's whole story.
---@return number y Below them
local function addDoneCards(y, doneQuests, isGiverShown)
    for _, quest in ipairs(doneQuests) do
        y = addDoneCard(y, quest, isGiverShown) + CARD.gap
    end
    return y
end

---One run: its fold (how much is done and ready), the hand-in that opens it, its checks, then its quests as cards:
---the first run's done ones first, quiet.
---@param doneQuests table[] The dungeon's quests done (DungeonRuns.composeDone), for the first run; none for the rest
---@return number y Below it
local function addRun(y, trip, dungeon, doneQuests)
    local title = ns.L("Run %d", trip.index) .. (trip.index == 1 and (DOT .. ns.L("now")) or "")
    local note = composeRunNote(trip, doneQuests)
    local isOpen
    y, isOpen = QuestPage.addFold(y, "dungeonRun" .. trip.index, dungeon.areaId, title, note, trip.index == 1)
    if trip.afterTitle then
        y = addNote(y - 4, ns.L("Once %s is handed in", trip.afterTitle))
    end
    if not isOpen then
        return addNote(y, composeRunSummary(trip)) + 6
    end
    y = addRunChecks(y + 2, trip)
    return addCards(addDoneCards(y, doneQuests), trip)
end

local NO_QUESTS = {}

---@param doneQuests table[] The dungeon's quests done, shown in the first run
---@return number y Below the runs
local function addRuns(y, plan, dungeon, doneQuests)
    for _, trip in ipairs(plan.runs) do
        y = addRun(y, trip, dungeon, trip.index == 1 and doneQuests or NO_QUESTS)
    end
    return y
end

---@return table run The run without the quests further on in their stories, for the Spoilers choice that keeps them
---back: they are counted, not named
local function withoutLaterSteps(run)
    local copy = {}
    for key, value in pairs(run) do
        copy[key] = value
    end
    copy.behindLeadIn = {}
    return copy
end

---@return string names Party members' names in their class colours, the player first when they are one of them
local function composeNames(names, colorByName, isPlayerIncluded)
    local shown = {}
    if isPlayerIncluded then
        shown[1] = ns.L("You")
    end
    for _, name in ipairs(names) do
        local color = colorByName[name]
        shown[#shown + 1] = color and colorText(name, color) or name
    end
    return table.concat(shown, ", ")
end

---@return string text Who has a quest, who could take it, who did it, who cannot
local function composeWho(quest, colorByName)
    local states, parts = quest.states, {}
    if quest.isMine or #states.has > 0 then
        parts[#parts + 1] = ns.L("Has it: %s", composeNames(states.has, colorByName, quest.isMine))
    end
    local labels = {
        { key = "can", text = "Can take it: %s" },
        { key = "unknown", text = "Not on it: %s" },
        { key = "done", text = "Done it: %s" },
        { key = "cannot", text = "Can't: %s" },
    }
    for _, label in ipairs(labels) do
        if #states[label.key] > 0 then
            parts[#parts + 1] = ns.L(label.text, composeNames(states[label.key], colorByName, false))
        end
    end
    return table.concat(parts, DOT)
end

---A small red button on the panel, as the game's own: Share.
local function addPanelButton(right, y, text, handleClick, data)
    local width = #text * 6 + 16
    State.detail:addRect(right - width, y, width, 16, PANEL.rim, 4)
    State.detail:addRect(right - width + 1, y + 1, width - 2, 14, Style.RED_BUTTON_LIT, 5)
    State.detail:addText(text, right - width, y + 2, {
        font = "GameFontNormalSmall",
        color = COLORS.gold,
        width = width,
        justify = "CENTER",
        isSingleLine = true,
    })
    State.detail:addButton(right - width, y, width, 16, handleClick, data)
    return width
end

---The party's members, a line each: their name in their class colour, their level, class and where they are, and
---how many of the run's quests they have.
---@return number y Below them
local function addMembers(y, party, left, width)
    for _, member in ipairs(party.members) do
        State.detail:addText(
            member.name,
            left,
            y,
            { font = "GameFontNormal", color = member.color or COLORS.white, width = 74, isSingleLine = true }
        )
        local info = string.format("%s %s", tostring(member.level or "?"), member.className or "")
        State.detail:addText(info .. (member.zoneName and (DOT .. member.zoneName) or ""), left + 78, y + 1, {
            font = "GameFontHighlightSmall",
            color = COLORS.grey,
            width = width - 78 - 40,
            isSingleLine = true,
        })
        State.detail:addText(ns.L("%d of %d", member.questCount, #party.quests), left + width - 40, y + 1, {
            font = "GameFontHighlightSmall",
            color = COLORS.white,
            width = 40,
            justify = "RIGHT",
            isSingleLine = true,
        })
        y = y + 18
    end
    return y
end

---@return number y Below a small gold heading inside the panel
local function addPanelHeading(y, text, left)
    State.detail:addText(text, left, y, { font = "GameFontNormalSmall", color = COLORS.gold, isSingleLine = true })
    return y + 15
end

---The run's quests, each with who of the party has it and who could; Share where the player can give it.
---@return number y Below them
local function addPartyQuests(y, party, colorByName, left, width)
    y = addPanelHeading(y + 4, ns.L("This run's quests"), left)
    for _, quest in ipairs(party.quests) do
        local canShare = quest.isMine and (#quest.states.can + #quest.states.unknown) > 0
        local buttonWidth = canShare and addPanelButton(left + width, y, ns.L("Share"), shareQuest, quest.questId) or 0
        y = y
            + State.detail:addText(
                quest.title,
                left,
                y,
                { font = "GameFontNormal", color = COLORS.gold, width = width - buttonWidth - 4, isSingleLine = true }
            )
        y = y
            + State.detail:addText(
                composeWho(quest, colorByName),
                left,
                y + 1,
                { font = "GameFontHighlightSmall", color = PANEL.label, width = width }
            )
            + 7
    end
    return y
end

---The party on the first run, on dark wood: its members, the run's quests and who has them, their own quests for
---the dungeon. The panel's ground is laid under it once its height is known.
---@return number y Below it
local function addParty(y, party, dungeonId)
    local isOpen
    y, isOpen = QuestPage.addFold(
        y,
        "dungeonParty",
        dungeonId,
        ns.L("Your party"),
        ns.L("%d of %d", party.size, GROUP_SIZE),
        true
    )
    if not isOpen then
        return y
    end
    local top, left = y, PADDING + 9
    local width = State.detail.width - 2 * PADDING - 18
    local colorByName = {}
    for _, member in ipairs(party.members) do
        colorByName[member.name] = member.color
    end
    y = addPartyQuests(addMembers(y + 8, party, left, width), party, colorByName, left, width)
    if #party.own > 0 then
        y = addPanelHeading(y, ns.L("Their own quests here"), left)
        for _, entry in ipairs(party.own) do
            local name = entry.member.color and colorText(entry.member.name, entry.member.color) or entry.member.name
            y = y
                + State.detail:addText(
                    name .. ": " .. entry.title,
                    left,
                    y,
                    { font = "GameFontHighlightSmall", color = PANEL.label, width = width }
                )
                + 4
        end
    end
    y = y
        + State.detail:addText(
            ns.L("What a member has is known when they run OneMoreQuest or Questie."),
            left,
            y + 2,
            { font = "GameFontHighlightSmall", color = COLORS.grey, width = width }
        )
        + 10
    local panelWidth = State.detail.width - 2 * PADDING
    State.detail:addRect(PADDING, top, panelWidth, y - top, PANEL.edge)
    State.detail:addRect(PADDING + 1, top + 1, panelWidth - 2, y - top - 2, PANEL.rim, 1)
    State.detail:addRect(PADDING + 2, top + 2, panelWidth - 4, y - top - 4, PANEL.fill, 2)
    return y + 10
end

---What every run left gives together, in the Rewards block a quest's own page has at its foot: the experience, the
---money, every item, and a "Choose one" for each quest that offers a choice.
---@return table rewards In the shape QuestPage.setPageRewards takes for a page about several quests
local function composePageRewards(rewards)
    local items, choiceGroups = {}, {}
    for _, group in ipairs(rewards.groups) do
        if group.isChoice then
            choiceGroups[#choiceGroups + 1] = group.items
        else
            for _, item in ipairs(group.items) do
                items[#items + 1] = item
            end
        end
    end
    return {
        experience = rewards.experience,
        money = rewards.money,
        items = items,
        choices = {},
        choiceGroups = choiceGroups,
        isLoading = rewards.isLoading,
    }
end

---What has to wait for a level, a reputation or a profession, each saying which.
---@return number y Below them
local function addLater(y, quests)
    if #quests == 0 then
        return y
    end
    local width = State.detail.width - 2 * PADDING
    y = QuestPage.addHeading(y, ns.L("Later"))
    for _, quest in ipairs(quests) do
        local note = quest.availableAtLevel and ns.L("At level %d", quest.availableAtLevel)
            or quest.blocker and ns.Availability.getShownReason(quest.blocker)
            or quest.starterName
            or ""
        local top = y
        y = y
            + State.detail:addText(
                string.format("[%d] %s", quest.level or 0, quest.title),
                PADDING,
                y + 2,
                { font = "QuestFont", color = COLORS.ink, width = width, isSingleLine = true }
            )
        y = y
            + State.detail:addText(
                note,
                PADDING,
                y + 3,
                { font = "GameFontHighlightSmall", color = COLORS.softInk, width = width, isSingleLine = true }
            )
            + 8
        State.detail:addButton(PADDING - 4, top, width + 8, y - top, DungeonPage.openQuest, quest.questId)
    end
    return y + 8
end

---@return number y Below the quests handed in already
local function addDone(y, quests)
    if #quests == 0 then
        return y
    end
    local width = State.detail.width - 2 * PADDING
    y = QuestPage.addHeading(y, ns.L("Done here"))
    for _, quest in ipairs(quests) do
        State.detail:addIcon(PADDING, y + 1, 14, DONE_ICON, nil, 3)
        y = y
            + State.detail:addText(string.format("[%d] %s", quest.level or 0, quest.title), PADDING + 20, y, {
                font = "QuestFont",
                color = COLORS.softInk,
                width = width - 20,
                isSingleLine = true,
            })
            + 6
    end
    return y + 6
end

---@return number[] questIds The quests a run's checklist names, once each: those the party can bring along (the ones
---given inside, everyone takes in there)
local function getChecklistQuestIds(trip)
    local questIds, isListed = {}, {}
    for _, step in ipairs(trip.checklist) do
        if step.questId and not step.isShare and not isListed[step.questId] then
            isListed[step.questId] = true
            questIds[#questIds + 1] = step.questId
        end
    end
    return questIds
end

-- A finished dungeon's page: its picture across the top with a carved plate, what its quests gave, its quests as
-- cards, and the dungeons to go to next
local FINISHED = {
    pictureHeight = 110,
    pictureMiddle = 0.45, -- where down the dungeon's picture the band is cut
    plate = { height = 24, pad = 12, fill = { 0.13, 0.09, 0.045 }, rim = Style.SELECTED_EDGE, tick = 16 },
    nextCard = { height = 42, pad = 9 },
}

---@return number[] texCoord A band across a dungeon's picture, as wide as it and of the given shape: the journal's
---pictures are about twice as wide as tall (their files are of any shape), so the band is that share of its height
local function cropToBand(texCoord, width, height)
    local left, right, top, bottom = 0, 1, 0, 1
    if texCoord then
        left, right, top, bottom = texCoord[1], texCoord[2], texCoord[3], texCoord[4]
    end
    local half = (bottom - top) * math.min(1, 2 * height / width) / 2
    local middle = top + (bottom - top) * FINISHED.pictureMiddle
    middle = math.max(top + half, math.min(bottom - half, middle))
    return { left, right, middle - half, middle + half }
end

---The carved plate the finished page wears: the tick and "Every quest done", in gold on dark, centred on y.
local function addFinishedPlate(y)
    local plate, pageWidth = FINISHED.plate, State.detail.width
    local top, tickRoom = y - plate.height / 2, plate.tick + 6
    -- The words centred (the tick's room shifting them right), then the plate drawn round them as wide as they came:
    -- as pictures, so it lies over the dungeon's picture (the canvas draws its rectangles under every picture)
    local _, textWidth = State.detail:addText(ns.L("Every quest done"), tickRoom / 2, top + 6, {
        font = "GameFontNormal",
        color = COLORS.gold,
        width = pageWidth,
        justify = "CENTER",
        isSingleLine = true,
    })
    textWidth = math.min(type(textWidth) == "number" and textWidth or 120, pageWidth - 60)
    local width = tickRoom + textWidth + 2 * plate.pad
    local left = math.floor((pageWidth - width) / 2)
    State.detail:addImage(left - 1, top - 1, width + 2, plate.height + 2, PLAIN_TEXTURE, nil, plate.rim, 4)
    State.detail:addImage(left, top, width, plate.height, PLAIN_TEXTURE, nil, plate.fill, 5)
    addDoneTick(left + plate.pad, top + 5, plate.tick, 6)
end

---@return number y Below the picture and its plate (the plate alone without the journal's picture)
local function addFinishedPicture(y, dungeon)
    local art = ns.DungeonJournal and ns.DungeonJournal.getArt(dungeon.name)
    if not art then
        addFinishedPlate(y + FINISHED.plate.height / 2)
        return y + FINISHED.plate.height + 10
    end
    -- In the gold frame of the cards under it, within the page's margins
    local left, width, height, inset = PADDING, State.detail.width - 2 * PADDING, FINISHED.pictureHeight, CARD.inset
    local pictureWidth, pictureHeight = width - 2 * inset, height - 2 * inset
    local texCoord = cropToBand(art.texCoord, pictureWidth, pictureHeight)
    State.detail:addImage(left + inset, y + inset, pictureWidth, pictureHeight, art.texture, texCoord, nil, 1)
    State.detail:addNineSliceFrame(left, y, width, height, CARD.frame.atlas, CARD.frame, 2)
    addFinishedPlate(y + height)
    return y + height + FINISHED.plate.height / 2 + 10
end

---How many of the dungeon's quests are done, on the chronicle's dark wood (no experience: the game keeps no record of
---what a quest paid, and the database lacks many of Forever's).
---@return number y Below it
local function addFinishedGlance(y, done)
    return ns.ChroniclePage.addRewardStrip(State.detail, y, {
        {
            label = ns.L("Quests done"),
            value = ns.L("%d of %d", #done.quests, #done.quests),
            icon = ICONS .. "INV_Scroll_03",
            note = ns.L("The dungeon's quests you can have, lead-ins left out"),
        },
    }, 2)
end

---One dungeon to go to next, as a small card: its picture fading in from the right, its name, its levels and what
---there is to pick up. A click opens its page.
---@param nextDungeon { name: string, art: table?, text: string, handleClick: function, data: any }
---@return number y Below it
local function addNextDungeon(y, nextDungeon)
    local left, width, card = PADDING, State.detail.width - 2 * PADDING, FINISHED.nextCard
    local inset = CARD.inset
    State.detail:addRect(left + inset, y + inset, width - 2 * inset, card.height - 2 * inset, CARD.fill, 1)
    if nextDungeon.art then
        local pictureWidth = math.floor((width - 2 * inset) * CARD.pictureShare)
        local pictureLeft, pictureHeight = left + width - inset - pictureWidth, card.height - 2 * inset
        local texCoord = cropToBand(nextDungeon.art.texCoord, pictureWidth, pictureHeight)
        State.detail:addImage(
            pictureLeft,
            y + inset,
            pictureWidth,
            pictureHeight,
            nextDungeon.art.texture,
            texCoord,
            nil,
            0
        )
        State.detail:addFade(pictureLeft, y + inset, pictureWidth, pictureHeight, CARD.fill, 1, 0.3, 1)
    end
    State.detail:addNineSliceFrame(left, y, width, card.height, CARD.frame.atlas, CARD.frame, 2)
    local textLeft, textWidth = left + card.pad + 2, width - 2 * card.pad
    local textY = y + card.pad - 2
    textY = textY
        + State.detail:addText(nextDungeon.name, textLeft, textY, {
            font = "GameFontNormal",
            color = COLORS.gold,
            width = textWidth,
            isSingleLine = true,
        })
    State.detail:addText(nextDungeon.text, textLeft, textY + 2, {
        font = "GameFontHighlightSmall",
        color = COLORS.white,
        width = textWidth,
        isSingleLine = true,
    })
    State.detail:addButton(left, y, width, card.height, nextDungeon.handleClick, nextDungeon.data)
    return y + card.height + CARD.gap
end

---A finished dungeon's page: its picture won, with the plate; what its quests gave; each quest as a quiet card with
---who gave it; then the dungeons at the player's level with quests to pick up.
---@param nextDungeons table[] As addNextDungeon takes them
---@return number y Below it
local function addFinished(y, row, nextDungeons)
    local done = ns.DungeonRuns.composeDone(row.run.done)
    y = addFinishedPicture(y, row.dungeon)
    y = addFinishedGlance(y, done) + 8
    y = addDoneCards(y, done.quests, true) + 4
    if #nextDungeons > 0 then
        y = QuestPage.addHeading(y, ns.L("Next, at your level"))
        for _, nextDungeon in ipairs(nextDungeons) do
            y = addNextDungeon(y, nextDungeon)
        end
    end
    return y
end

---The page's header: the dungeon's name, its levels, raid or dungeon, and its way in to click.
local function setHeader(row)
    local dungeon, place = row.dungeon, DungeonPage.getEntrancePlace(row.dungeon)
    -- (a dungeon with no level known leaves its levels out rather than leaving a hole in the list)
    local facts = {}
    facts[#facts + 1] = DungeonPage.composeLevels(row)
    facts[#facts + 1] = dungeon.isRaid and ns.L("Raid") or ns.L("Dungeon")
    local before = table.concat(facts, DOT) .. DOT
    if place then
        local wayText = string.format("%s %d, %d", ns.Database.getZoneName(place.mapZoneId), place.x, place.y)
        local zoneLink = { before = before, text = wayText, handleClick = showEntrance, data = place }
        QuestPage.setPageHeader(dungeon.name, before .. wayText, nil, nil, zoneLink)
    else
        QuestPage.setPageHeader(dungeon.name, before .. ns.L("Way in not known yet"))
    end
    QuestPage.setPageRewards(nil)
    QuestPage.setParchmentTint(true)
    return place
end

---Draws a dungeon's page.
---@param run table The row's run with only what the Spoilers choice lets be named (List.keepRunToPickUp)
---@param told { isStoryHidden: boolean } What the Spoilers choice keeps back
---@param nextDungeons table[] For a finished dungeon: where to go next (addNextDungeon)
---@return number height
function DungeonPage.draw(row, run, told, nextDungeons)
    local dungeon = row.dungeon
    local place = setHeader(row)
    local y = 12
    if dungeon.isLearned then
        local text =
            "Not in the quest database: known from another addon or your own runs, so more quests may be done here."
        y = QuestPage.addBody(y, ns.L(text), COLORS.softInk) + 8
    end
    if row.isDone then
        y = addFinished(y - 12, row, nextDungeons or NO_QUESTS)
        State.shownDungeon = { name = dungeon.name, entrance = place, areaId = dungeon.areaId, hasRuns = false }
        return y + PADDING
    end
    local hiddenCount = told.isStoryHidden and #run.behindLeadIn or 0
    local plan = ns.DungeonRuns.compose(hiddenCount > 0 and withoutLaterSteps(run) or run, {
        dungeonId = dungeon.areaId,
        minLevel = row.minLevel,
        maxLevel = row.maxLevel,
        isRaid = dungeon.isRaid,
    })
    -- (what the runs are worth: not where the Spoilers choice keeps rewards back)
    local isRewardShown = not ns.Spoilers.isActive() or ns.Spoilers.getChoice("rewards") == "shown"
    local rewards = isRewardShown and #plan.runs > 0 and ns.DungeonRuns.composeRewards(plan) or nil
    if rewards then
        y = addGlance(y, run, plan, rewards) + 4
    end
    local done = ns.DungeonRuns.composeDone(run.done)
    y = addRuns(y, plan, dungeon, done.quests)
    if hiddenCount > 0 then
        y = addNote(y, ns.Lp(hiddenCount, "%d more quest later in the story", "%d more quests later in the story")) + 8
    end
    local party = plan.runs[1] and ns.DungeonRuns.composeParty(dungeon.areaId, getChecklistQuestIds(plan.runs[1]))
    if party then
        y = addParty(y, party, dungeon.areaId)
    end
    y = addLater(y, run.notYet)
    if #plan.runs == 0 then
        y = addDone(y, run.done) -- (no run to show them in: only quests for later are left)
    end
    State.shownDungeon = { name = dungeon.name, entrance = place, areaId = dungeon.areaId, hasRuns = #plan.runs > 0 }
    return y + PADDING + QuestPage.setPageRewards(rewards and composePageRewards(rewards) or nil)
end
