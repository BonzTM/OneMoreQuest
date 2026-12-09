--@addons QuestieDB, OneMoreQuest, OpenMap
-- With OpenMap, the map dragged by the quest window's title strip stays where it was put: the drag is handed to
-- OpenMap's own handle, so OpenMap keeps the place and the map opens there again.
setProfile({ level = 40, race = "Tauren", class = "WARRIOR" })
moveTo(1412, 0.4, 0.5)
wait(2)
key("M")
wait(2)
local addon = require("addons").byName["onemorequest"].private
local map = G.WorldMapFrame
addon.MapDock.startMapDrag()
map:ClearAllPoints()
map:SetPoint("TOPLEFT", G.UIParent, "BOTTOMLEFT", 120, 600)
addon.MapDock.stopMapDrag()
wait(1)
local saved = G.OpenMapDB.worldmap.window
expect(type(saved) == "table" and math.abs(saved[3] - 120) < 1, "OpenMap keeps the place the drag left")
expect(addon.settings.mapSpot == nil, "and OneMoreQuest keeps none of its own beside it")
key("M")
wait(1)
if not map:IsShown() then
    key("M")
    wait(2)
end
expect(map:IsShown(), "the map is open again")
expect(math.abs(map:GetLeft() - 120) < 1, "where it was dragged to (left " .. tostring(map:GetLeft()) .. ")")
