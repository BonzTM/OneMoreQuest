-- Shift on a quest to pick up: the standing it gives, and in one line how many quests follow it in its chain and
-- what they pay together; with Spoilers counting chains only, the count alone. Nothing stands in from the left, and
-- what the quest pays is said once, on its title line.
setProfile({ level = 48, race = "Tauren", class = "WARRIOR" })
moveTo(1412, 0.4, 0.5)
wait(3)
local addon = require("addons").byName["onemorequest"].private
local sim = require("sim")
local QUEST_ID = 2965 -- Portents of Uldum: the first of a chain, with standing for Thunder Bluff
local OTHER_QUEST_ID = 4641 -- any other quest, listed under the same heading

local function detailsText(questIds)
    local tooltip = G.GameTooltip
    tooltip:SetOwner(G.UIParent, "ANCHOR_CURSOR")
    tooltip:ClearLines()
    tooltip:AddLine("A quest giver")
    for _, questId in ipairs(questIds) do
        addon.QuestTooltip.addTitle(tooltip, addon.QuestText.getQuestName(questId), questId, nil, true)
        addon.QuestTooltip.addDetails(tooltip, questId, { isBrief = true })
    end
    tooltip:Show()
    local lines = {}
    for index = 1, tooltip:NumLines() do
        local left, right = G["GameTooltipTextLeft" .. index], G["GameTooltipTextRight" .. index]
        local rightText = right and right:IsShown() and right:GetText()
        lines[#lines + 1] = (left:GetText() or "") .. (rightText and rightText ~= "" and ("  >> " .. rightText) or "")
    end
    return table.concat(lines, "\n")
end

local later = addon.Chain.getNextQuestIds(QUEST_ID)
expect(#later >= 1, "the quest has a quest after it")

expect(detailsText({ QUEST_ID }):find("in its chain", 1, true) == nil, "without Shift nothing of the chain")
sim.modifiers.shift = true
local text = detailsText({ QUEST_ID, OTHER_QUEST_ID })
io.write("TOOLTIP chain:\n", text, "\n")
expect(text:find("\nThen %d+ more quests in its chain  >> [%d,]+ XP") ~= nil, "Shift: the chain in one line, summed")
expect(text:find(addon.QuestText.getQuestName(later[1]), 1, true) == nil, "its quests are not listed one by one")
expect(text:find("\n+10 ", 1, true) ~= nil, "the standing it gives, flush left")
expect(text:find("\n ", 1, true) ~= nil, "an empty line sets the second quest apart")
expect(text:find("\n  ", 1, true) == nil, "and nothing stands in from the left")
expect(text:find("Rewards:", 1, true) == nil, "what it pays is on its title line only")
expect(text:find("From level", 1, true) == nil, "the level of a quest the character can take is not said")

-- Spoilers: chains counted only
addon.Spoilers.setPreset("hints")
text = detailsText({ QUEST_ID })
io.write("TOOLTIP chain, hints:\n", text, "\n")
expect(text:find("in its chain", 1, true) ~= nil, "Hints: the chain is counted")
expect(text:find("in its chain  >> ", 1, true) == nil, "without what it pays")
addon.Spoilers.setPreset("guide")
sim.modifiers.shift = false
G.GameTooltip:Hide()
