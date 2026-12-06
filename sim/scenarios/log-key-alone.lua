--@addons QuestieDB, OneMoreQuest
--@login race=Orc,class=WARRIOR,level=6
-- The quest log key can open the quest window by itself, without the map (Settings, Quest window, The quest log key
-- opens): it opens and closes the window alone; the map's key still opens the map with the window beside it, and
-- takes a lone window back; as it comes, the key opens the map as ever.
setProfile({ level = 6, race = "Orc", class = "WARRIOR" })
moveTo(1411, 0.43, 0.68)
local addon = require("addons").byName["onemorequest"].private
accept(788)
wait(2)
local map = G.WorldMapFrame
local window = G.OneMoreQuestLog
local function press(name)
    key(name)
    wait(0.6)
end
local function choose(value)
    addon.settings.logKeyOpens = value
    addon.SettingsPage.apply()
    wait(0.3)
end

press("L")
expect(map:IsShown() and addon.Log.isOpen(), "as it comes, the quest log key opens the map with the quest log")
press("L")
expect(not map:IsShown(), "and closes it")

choose("alone")
press("L")
expect(not map:IsShown(), "by itself: the key opens no map")
expect(window:IsVisible() and addon.Log.isAlone(), "the quest window stands alone")
expect(window:GetParent() == G.UIParent, "on the screen, not on the map")
press("L")
expect(not window:IsVisible() and not map:IsShown(), "pressed again, the key closes the window")
expect(not addon.Log.isAlone(), "which is the map's again")

-- The map's key opens the map with the window beside it, and takes a lone window with it
press("L")
press("M")
expect(
    map:IsShown() and addon.Log.isOpen() and not addon.Log.isAlone(),
    "the map key docks a lone window beside the map"
)
press("L")
expect(not map:IsShown() and not window:IsVisible(), "the quest log key then closes the window with its map")
press("M")
expect(map:IsShown() and addon.Log.isOpen(), "the map key still opens the map with the quest log")
press("M")
expect(not map:IsShown(), "and closes it")

-- A fight over leaves a lone window where it stands: the map is not brought out for it
press("L")
addon.Log.openMapAfterCombat()
wait(0.3)
expect(window:IsVisible() and addon.Log.isAlone() and not map:IsShown(), "after a fight the window stays by itself")
press("L")

choose("map")
press("L")
expect(map:IsShown() and addon.Log.isOpen(), "switched back, the key opens the map with the quest log again")
press("L")

-- By itself, the window opens no map: a quest clicked in its list shows its page there, and a quest clicked in the
-- tracker opens the window alone on it. A place asked for by name still opens the map.
accept(4402)
wait(1)
choose("alone")
press("L")
addon.LogActions.selectQuest(4402)
wait(0.6)
expect(not map:IsShown(), "a quest clicked in the lone window opens no map")
expect(addon.Log.getSelectedQuestId() == 4402 and window:IsVisible(), "its page is open in the window")
addon.LogActions.selectQuest(788)
wait(0.6)
expect(not map:IsShown() and addon.Log.getSelectedQuestId() == 788, "nor does the next quest clicked")
press("L")
local entry
for _, group in ipairs(addon.Model.compose(nil).groups) do
    for _, candidate in ipairs(group.entries) do
        entry = candidate.questId == 4402 and candidate or entry
    end
end
expect(addon.Tracker.openInLog(entry) == true, "a quest clicked in the tracker is opened")
wait(0.6)
expect(not map:IsShown() and addon.Log.isAlone(), "in the window by itself, without the map")
expect(addon.Log.getSelectedQuestId() == 4402, "on that quest")
expect(addon.PublicAPI.showQuestOnMap(788) == true, "the quest asked for on the map still opens the map")
wait(0.6)
expect(map:IsShown() and not addon.Log.isAlone(), "which takes the window beside it")
press("M")
choose("map")
