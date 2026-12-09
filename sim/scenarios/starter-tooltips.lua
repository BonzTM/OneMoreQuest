--@login race=Tauren,class=WARRIOR,level=12
-- The quests a creature or an item starts or ends, on their tooltips (as Questie names them): hovering Ghost Howl
-- names The Demon Scarred Cloak, which the cloak it drops starts; hovering the cloak names it too. The one a quest is
-- handed in to names it with a "?" once it is ready. Explorer tells a drop's quest only once the item has dropped,
-- Purist never; the setting switches all of it off.
moveTo(1412, 0.47, 0.6) -- Mulgore
wait(1)
local addon = require("addons").byName["onemorequest"].private
local D = G.LibQuestieDB
local DROP_QUEST, CLOAK, GHOST_HOWL = 770, 4854, 3056

local function tooltipText()
    local lines = {}
    for index = 1, G.GameTooltip:NumLines() do
        local left = G["GameTooltipTextLeft" .. index]
        local right = G["GameTooltipTextRight" .. index]
        lines[#lines + 1] = (left and left:GetText() or "")
            .. " | "
            .. (right and right:IsShown() and right:GetText() or "")
    end
    return table.concat(lines, "\n")
end

local function hoverItem(itemId)
    G.GameTooltip:Hide()
    G.GameTooltip:SetOwner(G.UIParent, "ANCHOR_CURSOR")
    G.GameTooltip:SetItemByID(itemId)
    wait(0.1)
    return tooltipText()
end

local questName = D.Quest.Get(DROP_QUEST, "name")

-- A creature whose drop starts a quest names it, with a "!"
hoverCreature(GHOST_HOWL)
wait(0.1)
local text = tooltipText()
print(text)
expect(text:find(questName, 1, true), "Ghost Howl names the quest its cloak starts (" .. questName .. ")")
expect(text:find("!|r [12] ", 1, true), 'with a "!" and its level')

-- The item names the quest it starts
text = hoverItem(CLOAK)
print(text)
expect(text:find(questName, 1, true), "the cloak names the quest it starts")

-- Spoilers: Explorer tells a drop's quest once the item has dropped; Purist never
addon.Spoilers.setPreset("explorer")
hoverCreature(GHOST_HOWL)
wait(0.1)
expect(not tooltipText():find(questName, 1, true), "Explorer: not before the cloak dropped")
expect(not hoverItem(CLOAK):find(questName, 1, true), "nor on the cloak, never had")
loot(CLOAK)
wait(0.5)
expect(hoverItem(CLOAK):find(questName, 1, true), "the cloak in the bags names its quest")
addon.Spoilers.setPreset("purist")
hoverCreature(GHOST_HOWL)
wait(0.1)
expect(not tooltipText():find(questName, 1, true), "Purist: nothing told")
addon.Spoilers.setPreset("guide")

-- Switched off, neither says it; the creature's drop lines are a setting of their own
addon.settings.shouldShowStarterQuests = false
hoverCreature(GHOST_HOWL)
wait(0.1)
expect(not tooltipText():find(questName, 1, true), "switched off: not on the creature")
expect(not hoverItem(CLOAK):find(questName, 1, true), "nor on the item")
addon.settings.shouldShowStarterQuests = true

-- The quest taken, the item names it no more
accept(DROP_QUEST)
wait(0.5)
expect(not hoverItem(CLOAK):find(questName, 1, true), "in the log already: the cloak names it no more")

-- A quest ready to hand in: the one it goes to names it with a "?"
local finisherNpcId = (D.Quest.Get(DROP_QUEST, "finishedBy") or {})[1][1]
complete(DROP_QUEST)
wait(0.5)
hoverCreature(finisherNpcId)
wait(0.1)
text = tooltipText()
print(text)
expect(text:find("?|r [12] " .. questName, 1, true), 'the one it is handed in to names it, with a "?"')
local _, count = text:gsub(questName, "")
expect(count == 1, "once (" .. count .. ")")
