--@login race=Orc,class=WARRIOR,level=6
-- Two kinds other addons give through the public API (docs/API-nameplates-tracker.md):
--   "nameplates": a nameplate addon that draws plates of its own and hides the game's (as EllesmereUI does) says
--     where its plate is; the quest lines stand on its plate, under its own bar, placed by anchors alone;
--   "tracker": a crafting addon's reagents still to gather, drawn in the tracker under the quests, asked again only
--     once it says something changed, its line's click going back to it.
G.SetCVar("nameplateShowEnemies", "1")
setProfile({ level = 6, race = "Orc", class = "WARRIOR" })
moveTo(1411, 0.43, 0.68) -- Durotar, the Valley of Trials
local addon = require("addons").byName["onemorequest"].private
local api = G.OneMoreQuestAPI.GetInterface(1)
local CUTTING_TEETH = 788
local COPPER_ORE = 2770
local MEASURES = { "GetLeft", "GetRight", "GetTop", "GetBottom", "GetRect", "GetSize", "GetWidth", "GetHeight" }

-- The nameplate addon: a plate of its own on each of the game's, its bar lower and narrower than the game's, the
-- game's unit frame hidden under it
local hostPlates = {} -- [the game's nameplate] = its own plate
local function getHostPlate(nameplate)
    local plate = hostPlates[nameplate]
    if not plate then
        plate = G.CreateFrame("Frame", nil, nameplate)
        plate:SetSize(90, 30)
        plate:SetPoint("CENTER", nameplate, "CENTER", 0, -6)
        plate.health = G.CreateFrame("StatusBar", nil, plate)
        plate.health:SetSize(80, 8)
        plate.health:SetPoint("CENTER", plate, "CENTER", 0, 0)
        plate.name = plate:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        plate.name:SetPoint("BOTTOM", plate.health, "TOP", 0, 2)
        hostPlates[nameplate] = plate
    end
    return plate
end
local asked = { plates = 0 }
local isRegistered = api.RegisterIntegration({
    id = "FancyPlates",
    by = "FancyPlates",
    label = "Fancy Plates",
    providers = {
        nameplates = {
            getPlate = function(unit, nameplate)
                asked.plates = asked.plates + 1
                if not G.UnitCanAttack("player", unit) then
                    return nil -- (friendly plates stay the game's)
                end
                nameplate.UnitFrame:SetAlpha(0)
                local plate = getHostPlate(nameplate)
                plate.name:SetText(G.UnitName(unit))
                return { frame = plate, bar = plate.health, name = plate.name }
            end,
        },
    },
})
expect(isRegistered, "the nameplate addon registered")

-- The crafting addon: reagents to gather for its smelting, its counts as the bags say
local gatherer = { have = 3, clicks = {} }
isRegistered = api.RegisterIntegration({
    id = "Gatherer",
    by = "Gatherer",
    label = "Gatherer",
    providers = {
        tracker = {
            start = function(onChange)
                gatherer.onChange = onChange
            end,
            getSections = function()
                gatherer.asked = (gatherer.asked or 0) + 1
                return {
                    {
                        id = "smelting",
                        title = "Smelting: Copper Bar",
                        lines = {
                            {
                                id = COPPER_ORE,
                                text = "Copper Ore",
                                have = gatherer.have,
                                need = 10,
                                itemId = COPPER_ORE,
                            },
                            { id = "tin", text = "Tin Ore", have = 4, need = 4 },
                            { text = "Visit a forge" },
                        },
                    },
                }
            end,
            onClick = function(sectionId, lineId, mouseButton)
                gatherer.clicks[#gatherer.clicks + 1] = sectionId .. ":" .. tostring(lineId) .. ":" .. mouseButton
            end,
        },
    },
})
expect(isRegistered, "the crafting addon registered")
expect(type(gatherer.onChange) == "function", "started at once, the login settled")

accept(CUTTING_TEETH)
wait(0.5)
local boarId = G.LibQuestieDB.Quest.Get(CUTTING_TEETH, "objectives")[1][1][1]
local boarName = G.LibQuestieDB.Npc.Get(boarId, "name")
spawn(boarId, { distance = 12, bearing = 180 })
wait(0.5)

-- The boar's plate: our line on the addon's plate, under its bar, from its bar's left edge; nothing measured there
local function findGamePlate(name)
    for _, plate in ipairs(G.C_NamePlate.GetNamePlates()) do
        if plate.namePlateUnitToken and G.UnitName(plate.namePlateUnitToken) == name then
            return plate
        end
    end
    return nil
end
local gamePlate = findGamePlate(boarName)
expect(gamePlate ~= nil, "the boar has a plate")
local hostPlate = gamePlate and hostPlates[gamePlate]
expect(hostPlate ~= nil, "and the nameplate addon drew its own on it")
local function refuseMeasuring(isRefused)
    for _, region in ipairs({ hostPlate, hostPlate.health, hostPlate.name }) do
        for _, method in ipairs(MEASURES) do
            region[method] = isRefused
                    and function()
                        error("Action[FrameMeasurement] failed because[Can't measure restricted regions]", 2)
                    end
                or nil
        end
    end
end
if hostPlate then
    refuseMeasuring(true)
    addon.Nameplates.refresh()
    wait(0.3)
    refuseMeasuring(false)
    local parts = gamePlate.oneMoreQuestParts
    expect(parts and parts.holder:IsShown(), "our parts shown")
    expect(parts and parts.holder:GetParent() == hostPlate, "riding on the addon's plate, not the game's hidden one")
    local glyph = parts.lines[1].glyph
    expect(glyph:IsVisible(), "the line visible")
    local scale = glyph:GetEffectiveScale() / hostPlate:GetEffectiveScale()
    local barScale = hostPlate.health:GetEffectiveScale() / hostPlate:GetEffectiveScale()
    expect(
        math.abs(glyph:GetLeft() * scale - hostPlate.health:GetLeft() * barScale) < 0.5,
        "starting at the addon's bar's left edge"
    )
    expect(glyph:GetTop() * scale < hostPlate.health:GetBottom() * barScale, "under the addon's bar")
    expect(asked.plates > 0, "asked as the plate was drawn")
end
-- A picture: the simulator draws no world, so the plate is put in the middle of the screen, its addon's bar filled
if hostPlate then
    gamePlate:ClearAllPoints()
    gamePlate:SetPoint("CENTER", G.UIParent, "CENTER", 0, 60)
    hostPlate.health:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    hostPlate.health:SetStatusBarColor(0.8, 0.1, 0.1)
    hostPlate.health:SetMinMaxValues(0, 1)
    hostPlate.health:SetValue(1)
    wait(0.1)
end
saveScene("plate")

-- The tracker: the quest, then the crafting addon's section under it
addon.Tracker.refresh()
wait(0.3)
expectText("Smelting: Copper Bar")
expectText("Copper Ore")
expectText("Visit a forge")
local askedBefore = gatherer.asked
moveTo(1411, 0.4325, 0.68) -- (walking a few yards redraws the tracker: the addon is not asked for that)
wait(1)
expect(gatherer.asked == askedBefore, "walking: not asked again")
gatherer.have = 10
gatherer.onChange()
wait(0.5)
expect(gatherer.asked == askedBefore + 1, "asked again once it said its counts changed")
expectText("10/10 Copper Ore")
local clicked
for _, line in ipairs(addon.Tracker.getDrawnLines()) do
    if line.left:find("Copper Ore", 1, true) and not clicked then
        clicked = true
        line.row:GetScript("OnClick")(line.row, "LeftButton")
    end
end
expect(
    gatherer.clicks[1] == "smelting:2770:LeftButton",
    "the click went to the addon: " .. tostring(gatherer.clicks[1])
)
gatherer.have = 6
gatherer.onChange()
wait(0.5)
saveScene("integration-kinds")
