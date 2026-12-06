-- A quest that hands out a usable item (Egg Hunt's Digging Claw): the tracker offers its button, hovering shows
-- the item, clicking uses it (the game's spell-cast event) and starts its cooldown.
setProfile({ level = 25, race = "Scourge", class = "MAGE" })
moveTo(1413, 0.52, 0.31)
accept(868)
wait(1.5)
local game = require("game")
local index = G.C_QuestLog.GetLogIndexForQuestID(868)
local link = G.GetQuestLogSpecialItemInfo(index)
expect(link and link:find("Digging Claw", 1, true), "the game offers the Digging Claw as the quest's item")
local button = G.OneMoreQuestItemButton1
expect(button and button:IsVisible(), "OneMoreQuest's item button is shown beside the tracker")
if button then
    hover("OneMoreQuestItemButton1")
    wait(0.2)
    expectText("Digging Claw", "hovering it shows the item")
    local casts = 0
    local listener = G.CreateFrame("Frame")
    listener:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
    listener:SetScript("OnEvent", function()
        casts = casts + 1
    end)
    click("OneMoreQuestItemButton1")
    wait(0.2)
    expect(game.lastUsedItemId == 5059 and casts == 1, "clicking it uses the item")
end

-- A tracker moved to the screen's left edge has no room at its left: the button stands at its right (a player's
-- report: no button for a quest with an item)
local addon = require("addons").byName["onemorequest"].private
local tracker = G.OneMoreQuestTracker
expect(button:GetRight() <= tracker:GetLeft(), "the button stands at the tracker's left")
tracker:ClearAllPoints()
tracker:SetPoint("TOPLEFT", G.UIParent, "TOPLEFT", 4, -200)
addon.Tracker.refresh()
wait(0.3)
expect(button:IsVisible() and button:GetLeft() >= tracker:GetRight(), "at the screen's left edge, at its right")
expect(button:GetLeft() >= 0, "on the screen")

-- The quest's page promises the tracker's button only for a tracked quest
key("M")
wait(0.8)
addon.Log.selectQuest(868)
wait(0.3)
expectText("Use it from the button by") -- (the line wraps)
G.C_QuestLog.RemoveQuestWatch(868)
wait(1)
expect(not button:IsVisible(), "untracked, the quest has no button")
expectText("Use it from your bags; track the quest")
