--@login race=Orc,class=WARRIOR,level=6
-- "Quests in your log" (Settings, Map and minimap): left to the game's markers, OneMoreQuest draws nothing for the
-- quests of the log on the map or the minimap, tracked or selected, and still marks the quests to pick up; back on
-- OneMoreQuest's marks, they return.
setProfile({ level = 6, race = "Orc", class = "WARRIOR" })
moveTo(1411, 0.43, 0.68)
local addon = require("addons").byName["onemorequest"].private
accept(788) -- Cutting Teeth
wait(2)
key("M")
wait(1.5)

---@return boolean isDrawn, number others The quest's marks are on the world map; how many other quests' are
local function readMap(questId)
    local isDrawn, others = false, 0
    for _, drawnId in ipairs(addon.MapMarks.getDrawnQuestIds()) do
        if drawnId == questId then
            isDrawn = true
        else
            others = others + 1
        end
    end
    return isDrawn, others
end

---@return number count The quest's features in the kept drawing and its marks on the minimap
local function countElsewhere(questId)
    local count = 0
    for _, feature in ipairs(addon.MapMarks.composeFeatures()) do
        if feature.questId == questId then
            count = count + 1
        end
    end
    local places, spots, areas = addon.MinimapPins.compose(300)
    return count, #places, #spots + #areas
end

local isDrawn, givers = readMap(788)
local features, minimapMarks, minimapSpots = countElsewhere(788)
expect(isDrawn and features > 0, "OneMoreQuest's marks: the tracked quest is on the map")
expect(givers > 0, "with the quests to pick up")

addon.settings.logQuestMarks = "game"
addon.SettingsPage.apply()
wait(1)
local isDrawnNow, giversNow = readMap(788)
local featuresNow, minimapMarksNow, minimapSpotsNow = countElsewhere(788)
expect(not isDrawnNow and featuresNow == 0, "the game's markers: nothing of OneMoreQuest's for the tracked quest")
expect(giversNow == givers, "the quests to pick up are marked as before: " .. giversNow .. " of " .. givers)
expect(minimapMarksNow < minimapMarks or minimapSpotsNow < minimapSpots, "nor on the minimap")
expect(G.GetCVar("questPOI") == "1", "the game's Quest Objectives filter is on, so the game draws its own")

addon.settings.logQuestMarks = "ours"
addon.SettingsPage.apply()
wait(1)
expect(readMap(788), "OneMoreQuest's marks again: the tracked quest is back")
