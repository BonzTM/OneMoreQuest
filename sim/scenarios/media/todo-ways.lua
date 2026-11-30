--@addons QuestieDB, OneMoreQuest
-- The picture of a quest's To do for things to buy or make (0.19.0): Liquid Stone asks for a Healing Potion, which
-- vendors sell and First Aid makes, and a Lesser Invisibility Potion, which Alchemy makes. Each way is a row of its
-- own, the game's icon and a word first; no creature that drops them now and then is listed.
screen(1920, 1080)
setProfile({ level = 40, race = "Tauren", class = "SHAMAN" })
moveTo(1413, 0.52, 0.3) -- The Barrens, near the Crossroads
accept(715) -- Liquid Stone
wait(1)

key("M")
wait(0.5)
local addon = require("addons").byName["onemorequest"].private
addon.Log.selectQuest(715)
wait(0.5)
expectText("Healing Potion", "the quest's page opens")
expectText("Buy", "a vendor sells it")
expectText("Make", "a profession makes it")
saveScene("todo-ways", { only = { "OneMoreQuestLog" } })
