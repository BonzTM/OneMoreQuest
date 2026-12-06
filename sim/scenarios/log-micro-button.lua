--@login race=Orc,class=WARRIOR,level=6
-- The quest log's button on the micro menu, and a macro's /click of it (a player's report: the macro opened the
-- quest log but did not close it): it opens the map with the quest window, and pressed again closes it.
setProfile({ level = 6 })
accept(788)
wait(1)
local window = G.OneMoreQuestLog
expect(type(G.ToggleQuestLog) == "function", "the game has its quest log toggle")
G.ToggleQuestLog()
wait(0.5)
expect(G.WorldMapFrame:IsShown() and window:IsVisible(), "the button opens the map with the quest window")
G.ToggleQuestLog()
wait(0.5)
expect(not G.WorldMapFrame:IsShown(), "pressed again, it closes the map")
G.ToggleQuestLog()
wait(0.5)
expect(G.WorldMapFrame:IsShown() and window:IsVisible(), "and opens it again")

-- From the map key's version (no quest window asked for): the button brings the quest log's version out
key("M")
wait(0.5)
key("M")
wait(0.5)
expect(G.WorldMapFrame:IsShown(), "the map by its own key")
G.ToggleQuestLog()
wait(0.5)
expect(G.WorldMapFrame:IsShown() and window:IsVisible(), "the button brings the quest window out beside it")
