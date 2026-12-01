--@addons QuestieDB, OneMoreQuest, ForeverDungeonJournal
-- The release's picture of a dungeon's runs: Uldaman for an Orc warrior, each quest a card with its route (where it
-- is taken, done and handed in: lilac inside, its zone outside) and a storyline unfolded step by step.
screen(1920, 1080)
setProfile({ level = 41, race = "Orc", class = "WARRIOR" })
moveTo(1418, 0.45, 0.20) -- the Badlands, by the dig
accept(709) -- Solution to Doom
accept(2283) -- Necklace Recovery
wait(3)
click("Choose") -- the journal's first question at login
wait(0.5)
key("M")
wait(0.5)
local addon = require("addons").byName["onemorequest"].private
addon.Log.showDungeon(1337)
wait(0.5)
expectText("Run 1")
G.OneMoreQuestLogDetail:SetVerticalScroll(120) -- (to the first run: its cards, and Take 2's storyline unfolded)
wait(0.3)
saveScene("dungeon-runs", { only = { "OneMoreQuestLog" } })
