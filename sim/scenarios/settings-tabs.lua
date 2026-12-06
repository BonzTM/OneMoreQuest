--@login race=Scourge,class=MAGE,level=30
-- Over the settings and the chronicle, whose sections are narrower than the tabs, the tab row is one way back: the
-- tab left for them, a click going back to it. Closing either, or going back from a quest's page in the one pane,
-- brings the tabs back (0.20 left them hidden until a /reload), and the list its own width.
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

---The tabs are put away and the one way back stands in their place, as wide as the narrow sections
local function expectBackShown(when)
    for index, tab in ipairs(State.frame.tabs) do
        expect(not tab:IsShown(), "tab " .. index .. " is put away " .. when)
    end
    local back = State.frame.sectionsBack
    expect(back and back:IsShown(), "the way back is shown " .. when)
    expect(back:GetWidth() < 220, "as narrow as the sections: " .. back:GetWidth())
    expect(
        State.list.frame:GetWidth() < 240,
        "the sections' list is narrow " .. when .. ": " .. State.list.frame:GetWidth()
    )
end

expectTabsShown("on the quests")
local listWidth = State.list.frame:GetWidth()
Log.openSettings(1)
wait(0.3)
expectBackShown("over the settings")
expect(Log.getView() == "settings", "the settings are open")
click("Done")
wait(0.3)
expect(Log.getView() == "quests", "Done goes back to the quests")
expectTabsShown("after Done")
expect(not State.frame.sectionsBack:IsShown(), "and the way back is put away")

Log.toggleChronicle()
wait(0.3)
expectBackShown("over the chronicle")
Log.toggleChronicle()
wait(0.3)
expectTabsShown("after the chronicle")
-- (the settings' sections reach over the list's scroll bar strip: the quests' list is its own width again, or its
-- scroll bar stood out of sight)
expect(
    math.abs(State.list.frame:GetWidth() - listWidth) < 0.5,
    "the list is as wide as before the settings and the chronicle: "
        .. State.list.frame:GetWidth()
        .. " of "
        .. listWidth
)

-- The way back clicked over the settings leaves them for the tab they were opened from
click(State.frame.tabs[2])
wait(0.3)
Log.openSettings(1)
wait(0.3)
click(State.frame.sectionsBack)
wait(0.3)
expect(Log.getView() == "quests", "the way back clicked over the settings leaves them")
expect(State.selectedTab == 2, "for the tab they were opened from")
expectTabsShown("after leaving the settings by the way back")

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
