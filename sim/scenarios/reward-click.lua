--@login race=Orc,class=WARRIOR,level=8
-- A click on a reward on a quest's page does what it does in the game's own quest log (a player's wish: to see how
-- a reward looks): the game's HandleModifiedItemClick gets the item's link, and tries it on with Ctrl, links it
-- with Shift.
setProfile({ level = 8 })
accept(837)
wait(1.5)
key("M")
wait(0.8)
local addon = require("addons").byName["onemorequest"].private
addon.Log.selectQuest(837)
wait(0.5)

local clickedLink
local savedHandle = G.HandleModifiedItemClick
G.HandleModifiedItemClick = function(link)
    clickedLink = link
    return true
end

-- (the simulator's quests reward no items: an item is put on the strip's first icon, as a reward's is)
local rewardIcon = addon.LogState.rewardsBlock.icons[1]
expect(rewardIcon ~= nil and rewardIcon:IsVisible(), "the quest's page shows its rewards")
local savedItem = rewardIcon.item
rewardIcon.item = { itemId = 5059, questId = 0, name = "Digging Claw" }
click(rewardIcon)
wait(0.2)
expect(
    type(clickedLink) == "string" and clickedLink:find("item:5059", 1, true) ~= nil,
    "a click hands the reward's link to the game (" .. tostring(clickedLink) .. ")"
)
rewardIcon.item = savedItem
G.HandleModifiedItemClick = savedHandle
