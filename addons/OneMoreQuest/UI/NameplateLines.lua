local _, ns = ...

-- The "lines" look of a creature's nameplate (NameplateParts): a row for each objective a quest wants of it, under the
-- bar or over the name, starting at the bar's left edge. A row's cells stand in columns: its marker (in the kind chosen
-- for the spawn markers, in its quest's colour), the count (3/7), the drop chance, and on your target what it is. The count and the chance are right-aligned
-- in columns as wide as their widest on the plate, so they line up however the rows mix (a kill has no chance, nor a
-- drop the data has none for; a chance runs from 0.5% to 100%), and the names after them.
local NameplateLines = {}
ns.NameplateLines = NameplateLines

local LOOK = {
    glyphSize = 12, -- the room a row's marker stands in: the cells after it line up against it, whatever the marker
    markerSize = 10, -- the marker's glyph (a square is drawn larger, as beside a plate)
    markerGlowSize = 14, -- its glow, a little past the glyph
    glyphGap = 5, -- between the marker's room and the first cell after it
    cellGap = 6, -- between two cells
    lineGap = 3, -- between two rows
    lineMargin = 7, -- between the bar (or the name) and the first row
    textColor = { 1, 1, 1 },
    chanceColor = { 0.55, 0.8, 1 }, -- as the creature tooltip writes a drop chance
    doneColor = { 0.5, 0.5, 0.5 },
}
local COLUMNS = { "count", "chance" } -- the cells in right-aligned columns, in this order; the name follows them

-- The texts of the rows being drawn, and their columns' widths: tables filled again for each plate
local rowCells = {}
local columnWidths = { count = 0, chance = 0 }
local cellColors = {} -- a row's columns' colours (filled for each row)
-- A column's room past its widest text as measured off the plate: the plate may draw the font a pixel wider
local COLUMN_SLACK = 1.1

---@class NameplateCells
---@field want NameplateWant The want, whose marker the row shows
---@field count string "3/7", or "" (not chosen, or a single one to get)
---@field chance string "25%", or "" (not chosen, a kill, or no chance known)
---@field name string What it is (on your target), or ""
---@field isDone boolean

---A want's row as texts: what the player chose to read after its marker. In a fight without details, the marker
---alone.
---@param want NameplateWant
---@param options NameplateOptions
---@param cells NameplateCells? A table to fill again (a new one without)
---@return NameplateCells cells
function NameplateLines.composeCells(want, options, cells)
    cells = cells or {}
    local isDetailed = options.isDetailed
    cells.want = want
    cells.count = isDetailed and options.isCountShown and want.required > 1 and (want.fulfilled .. "/" .. want.required)
        or ""
    cells.chance = isDetailed and options.isChanceShown and want.chance and ns.Drops.formatChance(want.chance) or ""
    cells.name = isDetailed and options.areNamesShown and want.label or ""
    cells.isDone = want.isDone == true
    return cells
end

-- Measures a cell's text: a text of our own, away from every plate (a plate's parts, and what is anchored to them,
-- may not be measured), in the rows' font
local measure

---@return number width How wide a cell's text is, in the rows' units (0 for none)
local function measureText(text)
    if text == "" then
        return 0
    end
    if not measure then
        local frame = ns.CreateFrame("Frame", nil, UIParent)
        frame:Hide()
        measure = ns.Widgets.createFontString(frame, "OVERLAY", "GameFontHighlightSmall")
    end
    measure:SetText(text)
    local width = measure:GetStringWidth()
    return type(width) == "number" and width > 0 and math.ceil(width * COLUMN_SLACK) or #text * 6
end

---@param cellsList NameplateCells[]
---@param count number How many of them
---@return table widths Each column's width ({ count, chance }): its widest text, 0 where no row has one
function NameplateLines.measureColumns(cellsList, count)
    for _, column in ipairs(COLUMNS) do
        columnWidths[column] = 0
    end
    for index = 1, count do
        for _, column in ipairs(COLUMNS) do
            columnWidths[column] = math.max(columnWidths[column], measureText(cellsList[index][column]))
        end
    end
    return columnWidths
end
NameplateLines.LOOK = LOOK

local function createCell(holder, justify)
    local cell = ns.Widgets.createFontString(holder, "OVERLAY", "GameFontHighlightSmall")
    cell:SetJustifyH(justify)
    cell:SetWordWrap(false)
    return cell
end

---@return table row A row's cells, made once per plate and reused
local function getRow(parts, index)
    local row = parts.lines[index]
    if not row then
        local holder = parts.holder
        -- The marker's room: an empty texture of a fixed size, which the cells after it and the next row line up
        -- against; the marker's two textures stand on its middle, as large as their kind is
        local glyph = holder:CreateTexture(nil, "BACKGROUND")
        glyph:SetSize(LOOK.glyphSize, LOOK.glyphSize)
        glyph:SetColorTexture(0, 0, 0, 0)
        local under = holder:CreateTexture(nil, "ARTWORK", nil, 1)
        under:SetPoint("CENTER", glyph, "CENTER", 0, 0)
        local over = holder:CreateTexture(nil, "OVERLAY", nil, 2)
        over:SetPoint("CENTER", glyph, "CENTER", 0, 0)
        row = {
            glyph = glyph,
            under = under,
            over = over,
            count = createCell(holder, "RIGHT"),
            chance = createCell(holder, "RIGHT"),
            name = createCell(holder, "LEFT"),
        }
        parts.lines[index] = row
    end
    return row
end

local function hideCell(cell)
    if cell:IsShown() then
        cell:Hide()
        cell:ClearAllPoints()
    end
end

---Shows a cell's text where it goes on its row: its point at an offset from the row's marker room. The cell is never
---given a width: it is as wide as its text, so nothing is cut short to "0/..." where the plate draws the font wider
---than it was measured off the plate (the game draws text at whole pixels, and a plate is smaller than the screen).
local function showCell(cell, text, point, glyph, x, color)
    cell:ClearAllPoints()
    cell:SetText(text)
    cell:SetTextColor(color[1], color[2], color[3])
    cell:SetPoint(point, glyph, "RIGHT", x, 0)
    cell:Show()
end

---Fills a row's cells and lines them up in the columns: the count and the chance each right-aligned at its column's
---right edge (a row without a text of its own in a column keeps the column's room, so the cells after it stay in
---line), the name after them.
local function layOutRow(row, cells, widths, options)
    row.glyph:Show()
    ns.NameplateParts.dressMarker(row.under, row.over, cells.want, options, LOOK.markerSize, LOOK.markerGlowSize)
    row.over:Show()
    local textColor = cells.isDone and LOOK.doneColor or LOOK.textColor
    local colors = cellColors
    colors.count, colors.chance = textColor, cells.isDone and LOOK.doneColor or LOOK.chanceColor
    local x, gap = 0, LOOK.glyphGap
    for _, column in ipairs(COLUMNS) do
        local cell, width = row[column], widths[column]
        if width > 0 then
            x = x + gap + width
            gap = LOOK.cellGap
            if cells[column] ~= "" then
                showCell(cell, cells[column], "RIGHT", row.glyph, x, colors[column])
            else
                hideCell(cell)
            end
        else
            hideCell(cell)
        end
    end
    if cells.name == "" then
        hideCell(row.name)
    else
        showCell(row.name, cells.name, "LEFT", row.glyph, x + gap, textColor)
    end
end

---@return number rise How far over the bar's top the rows start, in the rows' units: past the name, where the plate
---shows one (NameplateAnchors.getNameHeight), and the margin
local function getNameRise(anchors, options)
    return (ns.NameplateAnchors.getNameHeight(anchors) + LOOK.lineMargin) / options.scale
end

---Puts a row (its glyph, which the rest follow) where the player chose: the first under the bar (under what a
---nameplate addon shows there right now, its cast bar: anchors.under), or over the name, each next one under it (or
---over it), all at the bar's left edge.
---@param anchors NameplateAnchorSet
local function placeRow(row, previous, anchors, options)
    local glyph, bar = row.glyph, anchors.bar
    glyph:ClearAllPoints()
    if options.side == "top" then
        if previous then
            glyph:SetPoint("BOTTOMLEFT", previous.glyph, "TOPLEFT", 0, LOOK.lineGap)
        else
            glyph:SetPoint("BOTTOMLEFT", bar, "TOPLEFT", 0, getNameRise(anchors, options))
        end
    elseif previous then
        glyph:SetPoint("TOPLEFT", previous.glyph, "BOTTOMLEFT", 0, -LOOK.lineGap)
    else
        glyph:SetPoint("TOPLEFT", anchors.under or bar, "BOTTOMLEFT", 0, -LOOK.lineMargin / options.scale)
    end
end

---Hides the rows from this one on, their anchors cleared.
function NameplateLines.hide(parts, firstIndex)
    for index = firstIndex, #parts.lines do
        local row = parts.lines[index]
        hideCell(row.glyph)
        row.under:Hide()
        row.over:Hide()
        hideCell(row.count)
        hideCell(row.chance)
        hideCell(row.name)
    end
end

---Draws the rows and stacks them: under the bar, the first at the top; over the name, the last nearest it, so they
---read top to bottom in the same order either way.
---@param anchors NameplateAnchorSet Where on the plate (NameplateAnchors.find)
---@param wants NameplateWant[] The wants shown, in order
---@param count number How many of them
---@return table? last The cell farthest from the plate (its row's glyph), where the "+N" goes
function NameplateLines.draw(parts, anchors, wants, count, options)
    for index = 1, count do
        rowCells[index] = NameplateLines.composeCells(wants[index], options, rowCells[index])
    end
    local widths = NameplateLines.measureColumns(rowCells, count)
    local rows = parts.lines
    for index = 1, count do
        layOutRow(getRow(parts, index), rowCells[index], widths, options)
    end
    NameplateLines.hide(parts, count + 1)
    if count == 0 then
        return nil
    end
    local isTop = options.side == "top"
    for step = 1, count do
        local index = isTop and (count - step + 1) or step
        local previous = isTop and rows[index + 1] or rows[index - 1]
        placeRow(rows[index], step > 1 and previous or nil, anchors, options)
    end
    return (isTop and rows[1] or rows[count]).glyph
end
