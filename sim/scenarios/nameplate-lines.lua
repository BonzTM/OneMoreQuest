--@login race=Orc,class=WARRIOR,level=37
-- A quest creature's nameplate in the looks and choices the player has: a line per objective under the bar (the
-- default) or over the name, each with its count, drop chance and what it is; the most chosen,
-- then "+1"; icons beside the plate instead; only your target's plate (and the mouse's); the glyphs alone in a fight.
-- The plates refuse to be measured while our parts are placed, as they do in the game: everything is anchored.
G.SetCVar("nameplateShowEnemies", "1")
setProfile({ level = 37, race = "Orc", class = "WARRIOR" })
local addon = require("addons").byName["onemorequest"].private
local settings = addon.settings
local MARGIN = 7 -- (UI/NameplateParts.lua: between the bar, or the name, and the first line)
local MEASURES = { "GetLeft", "GetRight", "GetTop", "GetBottom", "GetRect", "GetSize", "GetWidth", "GetHeight" }

local function refuseOnPlates(isRefused)
    for _, plate in ipairs(G.C_NamePlate.GetNamePlates()) do
        local unitFrame = plate.UnitFrame
        for _, region in ipairs({ unitFrame, unitFrame.healthBar, unitFrame.HealthBarsContainer, unitFrame.name }) do
            for _, method in ipairs(MEASURES) do
                region[method] = isRefused
                        and function()
                            error("Action[FrameMeasurement] failed because[Can't measure restricted regions]", 2)
                        end
                    or nil
            end
        end
    end
end

---Draws every plate again as the game would, its parts measured only afterwards
local function redraw()
    refuseOnPlates(true)
    addon.Nameplates.refresh()
    wait(0.3)
    refuseOnPlates(false)
end

local function getPlate(name)
    for _, plate in ipairs(G.C_NamePlate.GetNamePlates()) do
        if plate.namePlateUnitToken and G.UnitName(plate.namePlateUnitToken) == name then
            return plate
        end
    end
    return nil
end

---@return string[] texts The plate's rows shown, first to last, each its cells' texts after one another
local function readLines(plate)
    local texts = {}
    local parts = plate and plate.oneMoreQuestParts
    for _, row in ipairs(parts and parts.holder:IsShown() and parts.lines or {}) do
        if row.glyph:IsShown() then
            local words = {}
            for _, cell in ipairs({ row.count, row.chance, row.name }) do
                if cell:IsShown() and (cell:GetText() or "") ~= "" then
                    words[#words + 1] = cell:GetText()
                end
            end
            texts[#texts + 1] = table.concat(words, " ")
        end
    end
    return texts
end

---@return number left A row's cell's left edge, in the plate frame's units
local function cellLeft(plate, index, cellName)
    local cell = plate.oneMoreQuestParts.lines[index][cellName]
    return cell:GetLeft() * cell:GetEffectiveScale() / plate.UnitFrame:GetEffectiveScale()
end

---@return number right A row's cell's right edge, in the plate frame's units (the right-aligned columns line up there)
local function cellRight(plate, index, cellName)
    local cell = plate.oneMoreQuestParts.lines[index][cellName]
    return cell:GetRight() * cell:GetEffectiveScale() / plate.UnitFrame:GetEffectiveScale()
end

local function countShownMarks(plate)
    local count = 0
    local parts = plate and plate.oneMoreQuestParts
    for _, mark in ipairs(parts and parts.holder:IsShown() and parts.marks or {}) do
        count = count + (mark:IsShown() and 1 or 0)
    end
    return count
end

---@return number position A region's top, bottom or left edge in the plate frame's units
local function edge(region, plate, which)
    local factor = region:GetEffectiveScale() / plate.UnitFrame:GetEffectiveScale()
    local EDGES = { top = region.GetTop, bottom = region.GetBottom, left = region.GetLeft }
    return EDGES[which](region) * factor
end

-- Cutting Teeth wants ten boars killed; a plain boar and a Crushridge elite (The Crown of Will) stand near
accept(518)
accept(788)
wait(0.5)
local boarId = G.LibQuestieDB.Quest.Get(788, "objectives")[1][1][1]
local boarName = G.LibQuestieDB.Npc.Get(boarId, "name")
local elite = spawn(2254, { distance = 12, bearing = 0 })
local boar = spawn(boarId, { distance = 12, bearing = 180 })
wait(0.5)

-- Lines, under the bar, by default
expect(settings.nameplateLook == "lines" and settings.nameplateLineSide == "bottom", "lines under the bar by default")
redraw()
local plate = getPlate(boarName)
local lines = readLines(plate)
expect(#lines == 1, "the boar's plate has one line (" .. #lines .. ")")
expect(lines[1] and lines[1]:find("0/10", 1, true) ~= nil, "with its count: " .. tostring(lines[1]))
expect(lines[1] and lines[1]:find(boarName, 1, true) ~= nil, "naming it, though it is not your target")
if plate then
    local line = plate.oneMoreQuestParts.lines[1].glyph
    local bar = plate.UnitFrame.HealthBarsContainer
    expect(math.abs(edge(line, plate, "top") - (edge(bar, plate, "bottom") - MARGIN)) < 0.5, "a little under the bar")
    expect(math.abs(edge(line, plate, "left") - edge(bar, plate, "left")) < 0.5, "starting at the bar's left edge")
end

-- Your target's line says what it is
target(boar)
wait(0.3)
redraw()
lines = readLines(getPlate(boarName))
expect(lines[1] and lines[1]:find(boarName, 1, true) ~= nil, "your target's line names it: " .. tostring(lines[1]))

-- Over the name
settings.nameplateLineSide = "top"
redraw()
plate = getPlate(boarName)
if plate then
    local line = plate.oneMoreQuestParts.lines[1].glyph
    local nameTop = edge(plate.UnitFrame.name, plate, "top")
    expect(edge(line, plate, "bottom") > nameTop, "over the name")
    expect(edge(line, plate, "bottom") - nameTop < MARGIN + 6, "close over it")
    expect(
        math.abs(edge(line, plate, "left") - edge(plate.UnitFrame.HealthBarsContainer, plate, "left")) < 0.5,
        "at the bar's left edge"
    )
end
settings.nameplateLineSide = "bottom"

-- A creature several quests want: each objective a line, the most chosen, then "+1"; done ones only when asked for
local getWants = addon.Nameplates.getWants
addon.Nameplates.getWants = function(npcId)
    if npcId ~= boarId then
        return getWants(npcId)
    end
    return {
        { kind = "kill", questId = 788, label = "Mottled Boar slain", fulfilled = 2, required = 10, isDone = false },
        {
            kind = "loot",
            questId = 518,
            label = "Boar Tusk",
            fulfilled = 3,
            required = 7,
            chance = 0.25,
            isDone = false,
        },
        {
            kind = "loot",
            questId = 518,
            label = "Boar Hide",
            fulfilled = 1,
            required = 5,
            chance = 0.004, -- (a rare one: "0.4%", wider than "25%")
            isDone = false,
        },
        { kind = "loot", questId = 518, label = "Boar Rib", fulfilled = 4, required = 4, chance = 0.15, isDone = true },
    }
end
redraw()
plate = getPlate(boarName)
lines = readLines(plate)
expect(#lines == 3, "three objectives still to do, three lines (" .. #lines .. ")")
expect(lines[2] and lines[2]:find("3/7", 1, true) and lines[2]:find("25%", 1, true), "a drop's count and chance")
expect(not plate.oneMoreQuestParts.more:IsShown(), "nothing more to count")
-- The columns line up whatever the rows hold: a kill without a chance, 25%, 0.4%; the names after them, in line
local nameLefts = { cellLeft(plate, 1, "name"), cellLeft(plate, 2, "name"), cellLeft(plate, 3, "name") }
expect(
    math.abs(nameLefts[1] - nameLefts[2]) < 0.5 and math.abs(nameLefts[2] - nameLefts[3]) < 0.5,
    string.format("the names start in line (%.1f, %.1f, %.1f)", nameLefts[1], nameLefts[2], nameLefts[3])
)
expect(math.abs(cellRight(plate, 2, "chance") - cellRight(plate, 3, "chance")) < 0.5, "the chances in one column")
settings.nameplateMaxWants = 2
redraw()
lines = readLines(plate)
expect(#lines == 2 and plate.oneMoreQuestParts.more:GetText() == "+1", "two at most, then +1")
settings.nameplateMaxWants = 3
settings.shouldShowNameplateDone = true
redraw()
expect(plate.oneMoreQuestParts.more:GetText() == "+1", "the done one too, past the three")
settings.shouldShowNameplateDone = false
settings.shouldShowNameplateChances = false
redraw()
lines = readLines(plate)
expect(lines[2] and not lines[2]:find("25%", 1, true), "drop chances off: " .. tostring(lines[2]))
settings.shouldShowNameplateChances = true

-- In a fight, without details: the glyphs alone
settings.shouldShowNameplateDetailsInFight = false
fire("PLAYER_REGEN_DISABLED")
wait(0.3)
lines = readLines(plate)
expect(lines[2] and not lines[2]:find("3/7", 1, true), "in a fight, no counts: " .. tostring(lines[2]))
fire("PLAYER_REGEN_ENABLED")
wait(0.3)
lines = readLines(plate)
expect(lines[2] and lines[2]:find("3/7", 1, true), "and they are back after it")
settings.shouldShowNameplateDetailsInFight = true

-- Icons: one beside the plate for each, its count under it
settings.nameplateLook = "icons"
redraw()
expect(countShownMarks(plate) == 3, "icons: three beside the plate (" .. countShownMarks(plate) .. ")")
expect(#readLines(plate) == 0, "and no lines")
expect(plate.oneMoreQuestParts.marks[2].count:GetText():find("3/7", 1, true), "each with its count under it")
---@return number left, number right, number top, number bottom A region's edges in the plate frame's units
local function box(region)
    local factor = region:GetEffectiveScale() / plate.UnitFrame:GetEffectiveScale()
    return region:GetLeft() * factor, region:GetRight() * factor, region:GetTop() * factor, region:GetBottom() * factor
end
-- At the right: past the level's box, which hangs off the bar's top-right corner
settings.nameplateIconSide = "right"
redraw()
local _, levelRight = box(plate.UnitFrame.PlayerLevelDiffFrame)
local markLeft = box(plate.oneMoreQuestParts.marks[1])
expect(
    markLeft >= levelRight,
    string.format("right: the icons start past the level (%.1f, %.1f)", markLeft, levelRight)
)
-- Over the name: from the bar's left edge, the counts under the icons clear of the name
settings.nameplateIconSide = "top"
redraw()
local barLeft = box(plate.UnitFrame.HealthBarsContainer)
local _, _, nameTop = box(plate.UnitFrame.name)
markLeft = box(plate.oneMoreQuestParts.marks[1])
local _, _, _, countBottom = box(plate.oneMoreQuestParts.marks[1].count)
expect(math.abs(markLeft - barLeft) < 0.5, "above: the icons start at the bar's left edge")
expect(
    countBottom > nameTop,
    string.format("above: the counts clear of the name (%.1f over %.1f)", countBottom, nameTop)
)
-- Under the bar: from the bar's left edge, just under it
settings.nameplateIconSide = "bottom"
redraw()
local _, _, _, barBottom = box(plate.UnitFrame.HealthBarsContainer)
local _, _, markTop = box(plate.oneMoreQuestParts.marks[1])
markLeft = box(plate.oneMoreQuestParts.marks[1])
expect(math.abs(markLeft - barLeft) < 0.5, "below: the icons start at the bar's left edge")
expect(
    markTop < barBottom and barBottom - markTop < 8,
    string.format("below: just under the bar (%.1f)", barBottom - markTop)
)
settings.nameplateIconSide = "left"
settings.nameplateLook = "lines"

-- The size chosen: the rows' glyphs as much smaller or larger as their text
settings.nameplateIconScale = 0.7
redraw()
local glyph = plate.oneMoreQuestParts.lines[1].glyph
local glyphLeft, glyphRight = box(glyph)
expect(
    math.abs((glyphRight - glyphLeft) - 12 * 0.7 * addon.NameplateParts.BASE_SCALE) < 0.5,
    "at 70%, the glyph is 70% as wide as at 100% (itself BASE_SCALE of its pixels)"
)
settings.nameplateIconScale = 1

-- The rows' markers in the kind chosen for the spawn markers: the game's own art, a kill's skull; then plain squares
settings.spawnMarker = "game"
redraw()
local killRow = plate.oneMoreQuestParts.lines[1]
expect(
    killRow.over:GetAtlas() == "DungeonSkull",
    "the game's art: a kill's row has its skull (" .. tostring(killRow.over:GetAtlas()) .. ")"
)
settings.spawnMarker = "square"
redraw()
expect(killRow.over:GetAtlas() == nil and killRow.over:IsShown(), "squares: a plain square")
settings.spawnMarker = "glyph"

-- Your target alone: the elite's plate, not your target, shows nothing
settings.nameplateScope = "target"
redraw()
expect(#readLines(getPlate("Crushridge Mauler")) == 0, "target alone: the elite's plate shows nothing")
expect(#readLines(getPlate(boarName)) == 3, "your target's does")
-- Your target and the mouse's: the elite shows while the mouse is over it
settings.nameplateScope = "mouse"
redraw()
expect(#readLines(getPlate("Crushridge Mauler")) == 0, "the elite, not under the mouse: nothing")
hoverEnemy(elite)
wait(0.3)
expect(#readLines(getPlate("Crushridge Mauler")) == 1, "the mouse over it: its line shows")
hoverEnemy(nil)
wait(0.3)
expect(#readLines(getPlate("Crushridge Mauler")) == 0, "the mouse gone: and goes")
settings.nameplateScope = "all"
redraw()
expect(#readLines(getPlate("Crushridge Mauler")) == 1, "every plate again")

addon.Nameplates.getWants = getWants
target(nil)
addon.Nameplates.refresh()
