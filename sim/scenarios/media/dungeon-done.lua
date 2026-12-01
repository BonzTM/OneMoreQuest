--@addons QuestieDB, OneMoreQuest, ForeverDungeonJournal
-- The release's picture of a dungeon all done: Shadowfang Keep, its picture under the plate, each quest with who
-- gives it, the dungeons at your level to go to next; the list beside it, each dungeon in its medallion.
screen(1920, 1080)
setProfile({ level = 29, race = "Orc", class = "WARRIOR" })
moveTo(1413, 0.47, 0.6) -- The Barrens
for _, questId in ipairs({ 1098, 1013, 1014 }) do -- Shadowfang Keep's three
    accept(questId)
    complete(questId)
    turnIn(questId)
end
wait(3)
click("Choose") -- the journal's first question at login
wait(0.5)
key("M")
wait(0.5)
click("Dungeons")
wait(0.5)
expectText("Shadowfang Keep")
click("Shadowfang Keep")
wait(0.5)
expectText("Every quest done")
saveScene("dungeon-done", { only = { "OneMoreQuestLog" } })
