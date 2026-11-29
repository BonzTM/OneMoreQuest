--@addons QuestieDB, OneMoreQuest, TomTom, Auctionator, TnnysMobLoot
-- The product page's picture of the Integrations settings: the other addons OneMoreQuest works with, filtered to those
-- on, each with its icon, what it brings and gives, and its switch. Real addons from the game's AddOns folder.
local addon = require("addons").byName["onemorequest"].private

screen(1920, 1080)
setProfile({ level = 33, race = "Scourge", class = "MAGE" })
moveTo(1413, 0.47, 0.6) -- The Barrens
accept(1109) -- Going, Going, Guano!
wait(1)
key("M")
wait(1)
local index
for candidate, section in ipairs(addon.SettingsPage.SECTIONS) do
    if section.kind == "integrations" then
        index = candidate
    end
end
expect(addon.Log.openSettings(index), "the settings open on the Integrations page")
wait(0.5)
click("On " .. addon.LogSettingsIntegrations.countStates().active)
wait(0.5)
expectText("Integrations")
saveScene("integrations", { only = { "OneMoreQuestLog" } })
