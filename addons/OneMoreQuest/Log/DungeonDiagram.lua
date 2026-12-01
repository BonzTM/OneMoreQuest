local _, ns = ...

-- A dungeon's runs as a diagram, drawn in the quest diagram's window (Log/Diagram.lua draws the boxes, the page
-- beside them and the window). A band a run, top to bottom; in a band, a lane a chain, its steps left to right with
-- an arrow between them, each a quest's box as the quest diagram has it. A quest done inside the dungeon (taken,
-- worked on or handed in there) has the dungeon's swirl on its box. A chain that goes on in a later run is joined to
-- it by a dashed line down: its next step waits for that run.
local DungeonDiagram = ns.LogDungeonDiagram
local Style = ns.LogStyle
local COLORS, DOT, MEDIA = Style.COLORS, Style.DOT, Style.MEDIA

local LAYOUT = { columnGap = 34, laneGap = 12, bandHeader = 30, bandGap = 22, swirl = 16, railRoom = 26 }
local LINE, DASH = { 0.62, 0.5, 0.24 }, { 0.62, 0.5, 0.24, 0.8 }
local BAND_RULE = { 0.42, 0.38, 0.28, 0.6 }

---@return table plan The dungeon's runs, as its page shows them (Spoilers' choices kept)
local function composePlan(dungeonId)
    local run = ns.LogList.keepRunToPickUp(ns.Availability.getDungeonRun(dungeonId), ns.LogList.getPickupChoice())
    local dungeon = ns.Database.getDungeon(dungeonId)
    return ns.DungeonRuns.compose(run, { dungeonId = dungeonId, isRaid = dungeon and dungeon.isRaid })
end

---A dashed line, as dashes along it: down (across = false) or across.
local function addDashes(canvas, x, y, length, isAcross)
    for offset = 0, length - 1, 7 do
        local dash = math.min(4, length - offset)
        if isAcross then
            canvas:addRect(x + offset, y, dash, 2, DASH, 1)
        else
            canvas:addRect(x, y + offset, 2, dash, DASH, 1)
        end
    end
end

---The dashed line from a chain's last box in one run to its next step in a later run, along a rail at the
---diagram's left edge so it passes no box: out of the one's left side, down the rail, into the other's at an
---arrow's point. Each link has a rail of its own, side by side.
local function addRunLink(canvas, link, left, top)
    local nodeHeight = ns.LogDiagram.NODE_HEIGHT
    local railX = left + LAYOUT.railRoom - 8 - (link.index - 1) * 5
    local fromY = top + link.from.y + nodeHeight / 2
    local toX, toY = left + link.to.x, top + link.to.y + nodeHeight / 2
    addDashes(canvas, railX, fromY - 1, left + link.from.x - railX, true)
    addDashes(canvas, railX, fromY, toY - fromY, false)
    addDashes(canvas, railX, toY - 1, toX - railX - 10, true)
    canvas:addIcon(toX - 12, toY - 6, 12, MEDIA .. "ChevronRight", LINE, 2)
end

---The arrow between two steps of a lane: a line from the one's side to the other's, its head at the later.
local function addStepArrow(canvas, box, left, top)
    local nodeWidth, nodeHeight = ns.LogDiagram.NODE_WIDTH, ns.LogDiagram.NODE_HEIGHT
    local x, middle = left + box.x - LAYOUT.columnGap, top + box.y + nodeHeight / 2
    canvas:addRect(x + 1, middle - 1, LAYOUT.columnGap - 9, 2, LINE, 1)
    canvas:addIcon(x + LAYOUT.columnGap - 12, middle - 6, 12, MEDIA .. "ChevronRight", LINE, 2)
    return nodeWidth
end

---@return string title A run's band heading: its number, and the hand-in that opens it
local function composeBandTitle(trip)
    local title = ns.L("Run %d", trip.index) .. (trip.index == 1 and (DOT .. ns.L("now")) or "")
    if trip.afterTitle then
        title = title .. "  |cff999999" .. ns.L("Once %s is handed in", trip.afterTitle) .. "|r"
    end
    return title
end

---Lays out one run's band: its heading, then its lanes, a row each.
---@return number y Below the band
local function layOutBand(layout, trip, y)
    local nodeWidth, nodeHeight = ns.LogDiagram.NODE_WIDTH, ns.LogDiagram.NODE_HEIGHT
    layout.bands[#layout.bands + 1] = { y = y, title = composeBandTitle(trip), isFirst = trip.index == 1 }
    y = y + LAYOUT.bandHeader
    for _, lane in ipairs(trip.lanes) do
        for index, questId in ipairs(lane.questIds) do
            local box = {
                questId = questId,
                x = LAYOUT.railRoom + (index - 1) * (nodeWidth + LAYOUT.columnGap),
                y = y,
                isInside = trip.isInsideById[questId] == true,
                hasArrow = index > 1,
                chainKey = lane.chainKey,
                runIndex = trip.index,
            }
            layout.boxes[#layout.boxes + 1] = box
            layout.width = math.max(layout.width, box.x + nodeWidth)
        end
        y = y + nodeHeight + LAYOUT.laneGap
    end
    return y + LAYOUT.bandGap
end

---Joins each chain's last box in a run to its first in the next run it goes on in.
local function linkRuns(layout)
    local lastByChain = {}
    for _, box in ipairs(layout.boxes) do
        local last = lastByChain[box.chainKey]
        if last and last.runIndex < box.runIndex and not box.hasArrow then
            layout.runLinks[#layout.runLinks + 1] = { from = last, to = box, index = #layout.runLinks + 1 }
        end
        lastByChain[box.chainKey] = box
    end
end

---The pieces under the boxes: each band's heading and rule, the arrows along the lanes, the dashed links between
---runs, and the swirl on a box done inside.
local function drawPieces(layout, canvas, left, top)
    local nodeWidth = ns.LogDiagram.NODE_WIDTH
    for _, band in ipairs(layout.bands) do
        if not band.isFirst then
            canvas:addRect(left - 6, top + band.y - 10, layout.width + 12, 1, BAND_RULE, 0)
        end
        canvas:addText(
            band.title,
            left,
            top + band.y + 4,
            { font = "GameFontNormal", color = COLORS.gold, isSingleLine = true, width = layout.width }
        )
    end
    for _, box in ipairs(layout.boxes) do
        if box.hasArrow then
            addStepArrow(canvas, box, left, top)
        end
        if box.isInside then
            local icon, color = ns.LogList.getDungeonIcon()
            canvas:addIcon(left + box.x + nodeWidth - 10, top + box.y - 6, LAYOUT.swirl, icon, color, 6)
        end
    end
    for _, link in ipairs(layout.runLinks) do
        addRunLink(canvas, link, left, top)
    end
end

---Lays out a dungeon's diagram for the diagram's window.
---@return { width: number, height: number, boxes: table[], caption: string, hint: string, drawPieces: function } layout
---Each box has questId and x, y from the diagram's top left
function DungeonDiagram.compose(dungeonId)
    local plan = composePlan(dungeonId)
    local dungeon = ns.Database.getDungeon(dungeonId)
    local layout = { width = 0, height = 0, boxes = {}, bands = {}, runLinks = {} }
    local y = 0
    for _, trip in ipairs(plan.runs) do
        y = layOutBand(layout, trip, y)
    end
    linkRuns(layout)
    layout.height = math.max(y - LAYOUT.bandGap, 0)
    layout.width = math.max(layout.width, 300)
    layout.caption = (dungeon and dungeon.name or "")
        .. DOT
        .. ns.Lp(#layout.boxes, "%d quest", "%d quests")
        .. DOT
        .. ns.Lp(#plan.runs, "%d run", "%d runs")
    layout.hint = ns.Widgets.getDungeonMarkup() .. " " .. ns.L("Inside the dungeon")
    layout.drawPieces = function(canvas, left, top)
        drawPieces(layout, canvas, left, top)
    end
    return layout
end
