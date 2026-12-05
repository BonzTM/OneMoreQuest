--@login race=Scourge,class=MAGE,level=30
-- Over the settings and the chronicle the tabs stay, none lit, and a click on one goes back to it. Closing either,
-- or going back from a quest's page in the one pane, brings the tabs back (0.20 left them hidden until a /reload).
moveTo(1413, 0.52, 0.30) -- The Barrens
accept(869) -- Raptor Thieves
wait(1)
key("M")
wait(0.5)
local addon = require("addons").byName["onemorequest"].private
local Log, State = addon.Log, addon.LogState

local function expectTabsShown(when)
    for index, tab in ipairs(State.frame.tabs) do
        expect(tab:IsShown(), "tab " .. index .. " is shown " .. when)
    end
end

expectTabsShown("on the quests")
Log.openSettings(1)
wait(0.3)
expectTabsShown("over the settings")
expect(Log.getView() == "settings", "the settings are open")
click("Done")
wait(0.3)
expect(Log.getView() == "quests", "Done goes back to the quests")
expectTabsShown("after Done")

Log.toggleChronicle()
wait(0.3)
expectTabsShown("over the chronicle")
Log.toggleChronicle()
wait(0.3)
expectTabsShown("after the chronicle")

-- A tab clicked over the settings leaves them for that tab
Log.openSettings(1)
wait(0.3)
click(State.frame.tabs[2])
wait(0.3)
expect(Log.getView() == "quests", "a tab clicked over the settings leaves them")
expect(State.selectedTab == 2, "and opens that tab")
expectTabsShown("after leaving the settings by a tab")

-- The one pane: a quest's page over the list's place puts the tabs away, and going back brings them again
addon.settings.questDetails = "own"
click(State.frame.tabs[1])
wait(0.3)
Log.selectQuest(869)
Log.setPageSpread(true)
wait(0.3)
expect(not State.frame.tabs[1]:IsShown(), "the tabs are put away over a quest's page in the one pane")
Log.setPageSpread(false)
wait(0.3)
expectTabsShown("back from a quest's page in the one pane")
addon.settings.questDetails = "beside"
