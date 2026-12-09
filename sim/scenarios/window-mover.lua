--@addons QuestieDB, OneMoreQuest
-- With an addon that moves the game's windows (OneForAll, BlizzMove and their like: a press and a release on the
-- map's own title bar, the place kept and given back at each opening), the map stays where it was dragged, by the
-- quest window's title strip or by the map's own bar: both hold the same place.
setProfile({ level = 40, race = "Tauren", class = "WARRIOR" })
moveTo(1412, 0.4, 0.5)
wait(2)
local addon = require("addons").byName["onemorequest"].private
local map = G.WorldMapFrame

-- The window mover: as such addons do it
local title = map.BorderFrame.TitleContainer
local kept, presses
presses = 0
title:HookScript("OnMouseDown", function()
    presses = presses + 1
end)
title:HookScript("OnMouseUp", function()
    kept = { map:GetLeft(), map:GetTop() }
end)
map:HookScript("OnShow", function()
    if kept then
        map:ClearAllPoints()
        map:SetPoint("TOPLEFT", G.UIParent, "BOTTOMLEFT", kept[1], kept[2])
    end
end)

local function reopen()
    key("M")
    wait(1)
    if not map:IsShown() then
        key("M")
        wait(2)
    end
    expect(map:IsShown(), "the map is open again")
end

key("M")
wait(2)
local scale = map:GetEffectiveScale() / G.UIParent:GetEffectiveScale()

-- Dragged by the quest window's title strip
addon.MapDock.startMapDrag()
map:ClearAllPoints()
map:SetPoint("TOPLEFT", G.UIParent, "BOTTOMLEFT", 120, 600)
addon.MapDock.stopMapDrag()
wait(1)
expect(presses == 1, "the drag was a press on the map's title bar for the window mover (" .. presses .. ")")
expect(kept and math.abs(kept[1] - 120) < 1, "which keeps the place the drag left")
local spot = addon.settings.mapSpot
expect(spot and math.abs(spot.left - 120 * scale) < 1, "as OneMoreQuest does")
reopen()
expect(math.abs(map:GetLeft() - 120) < 1, "it opens where it was dragged to (left " .. tostring(map:GetLeft()) .. ")")

-- Dragged by the map's own title bar: the window mover's drag, which OneMoreQuest hears nothing of
map:ClearAllPoints()
map:SetPoint("TOPLEFT", G.UIParent, "BOTTOMLEFT", 300, 650)
kept = { 300, 650 }
reopen()
expect(math.abs(map:GetLeft() - 300) < 1, "it opens where that drag left it (left " .. tostring(map:GetLeft()) .. ")")
spot = addon.settings.mapSpot
expect(spot and math.abs(spot.left - 300 * scale) < 1, "and OneMoreQuest keeps that place now")
G.UpdateUIPanelPositions(map)
expect(math.abs(map:GetLeft() - 300) < 1, "so the game's layout leaves it there")
