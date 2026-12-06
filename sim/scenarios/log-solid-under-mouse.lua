-- The map fades as the player moves and the quest window with it; with the mouse over the window, the window
-- stays solid (it no longer takes the map's alpha), and fades with the map again once the mouse leaves.
setProfile({ level = 12, race = "Orc", class = "WARRIOR" })
accept(844)
wait(1)
key("M")
wait(1)
local window = G.OneMoreQuestLog
expect(window:IsShown(), "the quest window is open beside the map")

local isOver = false
local savedIsMouseOver = window.IsMouseOver
window.IsMouseOver = function()
    return isOver
end

G.WorldMapFrame:SetAlpha(0.5)
wait(0.2)
expect(not window:IsIgnoringParentAlpha(), "away from the mouse the window fades with the map")
isOver = true
wait(0.2)
expect(window:IsIgnoringParentAlpha(), "under the mouse the window stays solid")
isOver = false
wait(0.2)
expect(not window:IsIgnoringParentAlpha(), "the mouse gone, it fades with the map again")
isOver = true
G.WorldMapFrame:SetAlpha(1)
wait(0.2)
expect(not window:IsIgnoringParentAlpha(), "a solid map leaves the window as it is")

window.IsMouseOver = savedIsMouseOver
