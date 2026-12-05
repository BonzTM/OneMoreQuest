--@addons QuestieDB, OneMoreQuest, OneMoreQuest_Example
--@login race=Orc,class=WARRIOR,level=6
-- The public API as an author uses it: the example addon (tools/examples/OneMoreQuest_Example, docs/API.md) loads
-- after OneMoreQuest, registers its prices and listens. Its prices count in OneMoreQuest's worth; it is listed in the
-- settings with a switch; switched off, its prices go; and putting a quest in focus is heard, a frame later.
setProfile({ level = 6, race = "Orc", class = "WARRIOR" })
moveTo(1411, 0.43, 0.68) -- Durotar, the Valley of Trials
local addon = require("addons").byName["onemorequest"].private
local CUTTING_TEETH = 788
local LINEN_CLOTH = 2589
accept(CUTTING_TEETH)
wait(2)

local integration = addon.Integrations.get("OneMoreQuest_Example")
expect(integration ~= nil, "the example registered itself")
expect(addon.Integrations.getState(integration) == "active", "and is in play")
expect(addon.Prices.getAuctionPrice(LINEN_CLOTH) == 25, "its price counts in OneMoreQuest's worth")

-- Listed with its switch, under its own name, saying who added it
for index, section in ipairs(addon.SettingsPage.SECTIONS) do
    if section.title == "Integrations" then
        addon.Log.openSettings(index)
    end
end
wait(0.5)
saveScene("settings")
-- The filter's "On" slab keeps the list to those in play: the example among them, badged its own
click("On " .. addon.LogSettingsIntegrations.countStates().active)
wait(0.3)
expectText("OneMoreQuest example")
expectText("Its own")
saveScene("settings-on")
click("All " .. addon.LogSettingsIntegrations.countStates().all)
wait(0.3)
-- Those whose addon is not enabled wait apart, in a folder folded shut: opened, Auctionator's is there, off
local absentCount = #addon.LogSettingsIntegrations.getAbsent()
expect(absentCount > 0, "OneMoreQuest's own integrations with addons not enabled here")
expect(addon.Integrations.getState(addon.Integrations.get("TomTom")) == "absent", "TomTom not enabled: absent")
addon.LogState.detail:setScroll(addon.LogState.detail.maxScroll or 0) -- (the folder closes the page)
wait(0.3)
click(absentCount .. " addons not enabled")
wait(0.3)
-- Down to Auctionator's, however long the page runs at its width
for _ = 1, 12 do
    if find("Its addon is not enabled.") and find("Auctionator") then
        break
    end
    wheel(absentCount .. " addons not enabled")
end
wait(0.3)
expectText("Auctionator")
expectText("Its addon is not enabled.")
saveScene("settings-folder")

addon.Integrations.setEnabled("OneMoreQuest_Example", false)
expect(addon.Prices.getAuctionPrice(LINEN_CLOTH) == nil, "switched off: its prices go")
addon.Integrations.setEnabled("OneMoreQuest_Example", true)

-- What it hears: the focus, told a frame after it changed (the quest was focused as it was taken: let go first)
local api = G.OneMoreQuestAPI.GetInterface(1)
api.FocusQuest(nil)
wait(0.1)
clearChat()
api.FocusQuest(CUTTING_TEETH)
wait(0.1)
expectChat("In focus: Cutting Teeth (0 of 1 done)")
