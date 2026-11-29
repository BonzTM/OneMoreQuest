local _, ns = ...
local CreateFrame = ns.CreateFrame -- (Core: frames made inside an open gamepad window)

-- What a creature's nameplate shows of the quests that want it (Nameplates.getWants), in the look the player chose:
--   "lines": a row for each objective, under the bar or over the name (NameplateLines draws them);
--   "icons": an icon for each beside the plate (left, right or over the name), glowing in its quest's colour as the
--     map's spawn icons do, its count under it.
-- This file holds a plate's parts (the holder at the player's size), where they stand on the plate, and the icons.
-- The client lets no addon measure a nameplate's parts ("can't measure restricted regions"): everything here is
-- placed by anchors alone, beside the outermost part on its side (NameplateAnchors: the game's plate as the game lays
-- it out, or a nameplate addon's as that addon says).
local NameplateParts = {}
ns.NameplateParts = NameplateParts

local ICON_SIZE, GLOW_SIZE = 14, 20 -- (the glow a little larger than the glyph: the quest's colour, not a cloud over the plate)
NameplateParts.ICON_SIZE, NameplateParts.GLOW_SIZE = ICON_SIZE, GLOW_SIZE -- (the settings' preview draws them too)
-- What the size setting's 100% draws at: in the game the lines' text at 0.8 was much smaller than the plate's own
-- (its name, its health), hard to read at a glance
NameplateParts.BASE_SCALE = 1.1

local LOOK = {
    gap = 4, -- between our parts and the plate's, in the plate's units
    iconStep = 2, -- icons side by side overlap their glows by this much
    numberedIconGap = 5, -- or stand this far apart, with counts under them
    countGap = 3, -- between an icon's glow and its count under it (the glow leaves room round the glyph)
    countLineSpacing = 4, -- between an icon's count and its drop chance under it
    countLineHeight = 14, -- a line of an icon's count, in its font, with that spacing
    gold = { 1, 0.82, 0 }, -- every quest's colour when the quests' own colours are off
    doneColor = { 0.5, 0.5, 0.5 },
    chanceHex = "8ccbff", -- as the creature tooltip writes a drop chance
}
local Anchors = ns.NameplateAnchors -- (where the parts go: the game's plate, or a nameplate addon's)
NameplateParts.ask = Anchors.ask

---@return table parts A plate's parts, made once per plate (the game reuses its plates for other units): a holder at
---the player's size, the icons and the lines on it, and the "+2" for the wants past the most shown
local function getParts(plate)
    local parts = plate.oneMoreQuestParts
    if not parts then
        parts = { marks = {}, lines = {} }
        parts.holder = CreateFrame("Frame", nil, plate)
        parts.holder:SetSize(1, 1)
        parts.more = ns.Widgets.createFontString(parts.holder, "OVERLAY", "GameFontHighlightSmall")
        plate.oneMoreQuestParts = parts
    end
    return parts
end

local function getMark(parts, index)
    local mark = parts.marks[index]
    if not mark then
        mark = CreateFrame("Frame", nil, parts.holder)
        mark:SetSize(GLOW_SIZE, GLOW_SIZE)
        -- Two textures, one under and one over, dressed as a spawn's marker is on the maps (MapMarks.dressSpawnMarker)
        mark.glow = mark:CreateTexture(nil, "ARTWORK", nil, 1)
        mark.glow:SetPoint("CENTER", mark, "CENTER", 0, 0)
        mark.icon = mark:CreateTexture(nil, "OVERLAY", nil, 2)
        mark.icon:SetPoint("CENTER", mark, "CENTER", 0, 0)
        mark.count = ns.Widgets.createFontString(mark, "OVERLAY", "GameFontHighlightSmall")
        mark.count:SetPoint("TOP", mark, "BOTTOM", 0, -LOOK.countGap)
        mark.count:SetSpacing(LOOK.countLineSpacing)
        parts.marks[index] = mark
    end
    return mark
end

---Hides what is past the parts in use, its anchors cleared (the game lays out every anchored region, hidden or not).
local function hideFrom(regions, firstIndex)
    for index = firstIndex, #regions do
        local region = regions[index]
        if region:IsShown() then
            region:Hide()
            region:ClearAllPoints()
        end
    end
end

---@return number[] color A want's colour: its quest's own, as its areas and spawn icons have on the maps, or gold
function NameplateParts.getWantColor(want, options)
    if want.isDone then
        return LOOK.doneColor
    end
    if not options.isColored then
        return LOOK.gold
    end
    return ns.MapMarks.getQuestColor(ns.QuestState.getWatchNumbers()[want.questId], want.questId)
end

---@param separator string Between the count and the chance: a space on a line, a new line under an icon
---@return string? text What a want's numbers say, as the player chose: its count (3/7) and its drop chance
local function composeNumbers(want, options, separator)
    local text = nil
    if options.isCountShown and want.required > 1 then
        text = want.fulfilled .. "/" .. want.required
    end
    if options.isChanceShown and want.chance then
        local chance = "|cff" .. LOOK.chanceHex .. ns.Drops.formatChance(want.chance) .. "|r"
        text = text and (text .. separator .. chance) or chance
    end
    return text
end

---@return number step How far the icons overlap their glows: a little, unless numbers stand under them
local function getIconStep(options)
    local hasNumbers = options.isDetailed and (options.isCountShown or options.isChanceShown)
    return hasNumbers and -LOOK.numberedIconGap or LOOK.iconStep
end

-- The wants a plate shows, chosen before they are laid out (lines over the name are stacked from the name up). One
-- table, filled again for each plate.
local shownWants = {}

---@return number rise How far the icons over the name stand above it for the counts under them, in the icons' units:
---as many lines as the most any of them has (a count, a chance), and the gap
local function getCountRise(count, options)
    local most = 0
    for index = 1, options.isDetailed and count or 0 do
        local want = shownWants[index]
        local lines = (options.isCountShown and want.required > 1 and 1 or 0)
            + (options.isChanceShown and want.chance and 1 or 0)
        most = math.max(most, lines)
    end
    return most > 0 and (most * LOOK.countLineHeight + LOOK.countGap) or 0
end

-- Where the first icon goes, by the player's side: beside the plate's outermost part (its whole glow clear of it), or
-- over the name or under the bar from the bar's left edge; the counts under icons over the name keep clear of it
local FIRST_MARK_PLACES = {
    left = function(mark, anchors, gap)
        mark:SetPoint("RIGHT", Anchors.getLeft(anchors), "LEFT", -gap, 0)
    end,
    right = function(mark, anchors, gap)
        mark:SetPoint("LEFT", Anchors.getRight(anchors), "RIGHT", gap, 0)
    end,
    top = function(mark, anchors, gap, options, countRise)
        local rise = Anchors.getNameHeight(anchors) / options.scale + gap + countRise
        mark:SetPoint("BOTTOMLEFT", anchors.bar, "TOPLEFT", 0, rise)
    end,
    bottom = function(mark, anchors, gap)
        mark:SetPoint("TOPLEFT", anchors.bar, "BOTTOMLEFT", 0, -gap)
    end,
}

---Puts the first icon where the player chose, each next one beside the one before: outwards to the left of the
---plate, else to the right.
---@param anchors NameplateAnchorSet
local function placeMark(mark, previous, anchors, options, countRise)
    local gap, step = LOOK.gap / options.scale, getIconStep(options)
    local side = FIRST_MARK_PLACES[options.side] and options.side or "left"
    if not previous then
        FIRST_MARK_PLACES[side](mark, anchors, gap, options, countRise)
    elseif side == "left" then
        mark:SetPoint("RIGHT", previous, "LEFT", step, 0)
    else
        mark:SetPoint("LEFT", previous, "RIGHT", -step, 0)
    end
end

---Dresses a want's marker (an icon's, a row's): in the kind chosen for the spawn markers, so a creature's plate and
---its spawn on the map say the same (with no markers chosen, the glyph on its glow); a square is drawn larger, alone
---beside a plate. A done one is faded.
---@param under table The texture under (the glow, the plate, the square's edge)
---@param over table The texture over (the glyph, the game's art, the square)
function NameplateParts.dressMarker(under, over, want, options, size, glowSize)
    local marker = ns.MapMarks.getSpawnMarker()
    marker = marker == "none" and "glyph" or marker
    local hasUnder = ns.MapMarks.dressSpawnMarker(
        under,
        over,
        marker,
        want.kind,
        NameplateParts.getWantColor(want, options),
        not want.isDone,
        marker == "square" and size * 1.6 or size,
        glowSize
    )
    under:SetShown(hasUnder)
end

---Dresses an icon for a want: its marker, and its count under it.
local function dressMark(mark, want, options)
    NameplateParts.dressMarker(mark.glow, mark.icon, want, options, ICON_SIZE, GLOW_SIZE)
    local numbers = options.isDetailed and composeNumbers(want, options, "\n")
    mark.count:SetText(numbers or "")
end

---The "+2" for the wants past the most shown, after the last part, outwards.
local function placeMore(parts, last, restCount, options)
    local more = parts.more
    more:ClearAllPoints()
    if restCount == 0 or not last then
        more:Hide()
        return
    end
    more:SetText("+" .. restCount)
    if options.look == "lines" then
        local isTop = options.side == "top"
        more:SetPoint(isTop and "BOTTOMLEFT" or "TOPLEFT", last, isTop and "TOPLEFT" or "BOTTOMLEFT", 0, 0)
    elseif options.side == "left" then
        more:SetPoint("RIGHT", last, "LEFT", getIconStep(options) - 4, 0)
    else
        more:SetPoint("LEFT", last, "RIGHT", 4 - getIconStep(options), 0)
    end
    more:Show()
end

---Puts the holder on the plate's own frame (the game's unit frame, or a nameplate addon's plate), so the parts take
---its scale (the nameplate size, the target's larger plate), at the size the player chose on top of it.
local function attachHolder(parts, parent, scale)
    local holder = parts.holder
    if holder:GetParent() ~= parent then
        holder:SetParent(parent)
        holder:ClearAllPoints()
        holder:SetPoint("CENTER", parent, "CENTER", 0, 0)
    end
    holder:SetFrameLevel((parent:GetFrameLevel() or 1) + 10)
    if holder:GetScale() ~= scale then
        holder:SetScale(scale)
    end
end

---@return number count How many of the wants the plate shows: the ones still to do (the done ones too where the
---player asked for those), the most the player chose; in shownWants
---@return number restCount How many more there are, for the "+N"
local function chooseShown(wants, options)
    local count, restCount = 0, 0
    for _, want in ipairs(wants) do
        if options.isDoneShown or not want.isDone then
            if count >= options.max then
                restCount = restCount + 1
            else
                count = count + 1
                shownWants[count] = want
            end
        end
    end
    for index = count + 1, #shownWants do
        shownWants[index] = nil
    end
    return count, restCount
end

---Dresses the icons and puts them side by side, outwards from the plate.
---@return table last The icon farthest from the plate, where the "+N" goes
local function drawMarks(parts, anchors, count, options)
    local last = nil
    local countRise = options.side == "top" and getCountRise(count, options) or 0
    for index = 1, count do
        local mark = getMark(parts, index)
        mark:ClearAllPoints()
        dressMark(mark, shownWants[index], options)
        placeMark(mark, last, anchors, options, countRise)
        mark:Show()
        last = mark
    end
    return last
end

---Draws a creature's wants on its plate, in the player's look, the most the player chose, then "+N" for the rest.
---@param wants NameplateWant[] Nameplates.getWants: the ones still to do first
---@param options NameplateOptions
function NameplateParts.draw(plate, unit, wants, options)
    local anchors = Anchors.find(plate, unit)
    if not anchors then
        NameplateParts.hide(plate)
        return
    end
    local parts = getParts(plate)
    attachHolder(parts, anchors.frame, options.scale)
    local count, restCount = chooseShown(wants, options)
    local isLines = options.look == "lines"
    local last
    if isLines then
        last = ns.NameplateLines.draw(parts, anchors, shownWants, count, options)
    else
        last = drawMarks(parts, anchors, count, options)
        ns.NameplateLines.hide(parts, 1)
    end
    hideFrom(parts.marks, isLines and 1 or count + 1)
    placeMore(parts, last, restCount, options)
    parts.holder:Show()
end

---Takes a plate's parts away (no quest wants its creature, or the plate went to another unit). Parts that rode on a
---nameplate addon's plate come back to the game's: that addon gives its plate to another unit in time, and must not
---carry them there.
function NameplateParts.hide(plate)
    local parts = plate.oneMoreQuestParts
    if not (parts and parts.holder:IsShown()) then
        return
    end
    local holder = parts.holder
    holder:Hide()
    if holder:GetParent() ~= plate then
        holder:ClearAllPoints()
        holder:SetParent(plate)
    end
end

---@return boolean isShown The plate shows parts of ours
function NameplateParts.isShown(plate)
    local parts = plate.oneMoreQuestParts
    return parts ~= nil and parts.holder:IsShown()
end
