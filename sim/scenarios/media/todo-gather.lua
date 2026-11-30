--@addons QuestieDB, OneMoreQuest
-- The picture of a quest's To do for herbs and goods (0.19.0): My First Alchemy Set asks for Empty Vials, sold in
-- nearly every town, and Peacebloom and Silverleaf, gathered with Herbalism (the zones they grow in, nearest first)
-- or bought from the vendor named.
screen(1920, 1080)
setProfile({ level = 12, race = "Tauren", class = "SHAMAN" })
moveTo(1413, 0.52, 0.3) -- The Barrens, near the Crossroads
accept(92109) -- My First Alchemy Set
wait(1)

key("M")
wait(0.5)
local addon = require("addons").byName["onemorequest"].private
addon.Log.selectQuest(92109)
wait(0.5)
expectText("Silverleaf", "the quest's page opens")
expectText("Gather", "its herbs are gathered")
saveScene("todo-gather", { only = { "OneMoreQuestLog" } })
