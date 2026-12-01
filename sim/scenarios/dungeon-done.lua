--@addons QuestieDB, OneMoreQuest
--@login race=Orc,class=WARRIOR,level=29
-- Dungeon quests done. In a dungeon still going, they stand first in its first run as quiet cards with the tick, and
-- the run's heading counts them. A dungeon all done gets a page of its own: its picture, "Every quest done", what its
-- quests give, each quest with who gives it, and the dungeons at the player's level to go to next.
local SHADOWFANG = { 1098, 1013, 1014 } -- Deathstalkers in Shadowfang, The Book of Ur, Arugal Must Die
local WAILING = { 1486, 959 } -- Deviate Hides, Trouble at the Docks
moveTo(1413, 0.47, 0.6) -- The Barrens
for _, questId in ipairs(SHADOWFANG) do
    accept(questId)
    complete(questId)
    turnIn(questId)
end
for _, questId in ipairs(WAILING) do
    accept(questId)
    complete(questId)
    turnIn(questId)
end
wait(1)

key("M")
wait(0.5)
click("Dungeons")
wait(0.5)

-- Shadowfang Keep, all done
expectText("Shadowfang Keep")
click("Shadowfang Keep")
wait(0.5)
expectText("Every quest done")
expectText("[26] The Book of Ur")
expectText("From High Executor Hadrec")
expectText("[27] Arugal Must Die")
expectText("Next, at your level")
saveScene("shadowfang-done", { only = { "OneMoreQuestLog" } })

-- Wailing Caverns, two of its quests done: first in its first run, counted in the run's heading
click("Wailing Caverns")
wait(0.5)
expectText("[17] Deviate Hides")
expectText("[18] Trouble at the Docks")
expectText("2 done", "the first run's heading counts the quests done")
expectNoText("Every quest done", "a dungeon still going keeps its runs")
saveScene("wailing-part-done", { only = { "OneMoreQuestLog" } })
