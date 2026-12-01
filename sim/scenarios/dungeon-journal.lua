--@addons QuestieDB, OneMoreQuest, ForeverDungeonJournal
--@login race=Orc,class=WARRIOR,level=41
-- Uldaman with the DungeonJournal addon: the journal is the word on a dungeon's quests, a wing's page joins its
-- dungeon, and the dungeon's mark on the map stands at its front door. QuestieDB gives Uldaman two ways in (the
-- front door at Badlands 44.6, 12.1 and the back door at 65.2, 43.5); a quest given inside is placed at both, and
-- the mark once stood halfway between them, out in the open.
setProfile({ level = 41 })
moveTo(1418, 0.45, 0.20) -- the Badlands, by the dig
local addon = require("addons").byName["onemorequest"].private
local journal = G.ForeverDungeonJournal_NS.DB
local ULDAMAN, SCARLET_MONASTERY = 1337, 796
-- Solution to Doom and Necklace Recovery in the log; The Platinum Discs is given inside, at the entrances
for _, questId in ipairs({ 709, 2283 }) do
    accept(questId)
end
wait(1.5)

---@return table<number, boolean> isListed The quests the journal's pages list
local function readJournalQuests(pageNames)
    local isListed = {}
    for _, pageName in ipairs(pageNames) do
        for _, quest in ipairs(journal[pageName].quests) do
            isListed[quest.id] = true
        end
    end
    return isListed
end

-- The journal's quests and no others
do
    local isListed = readJournalQuests({ "Uldaman" })
    local questIds = addon.Availability.getZoneQuestIds(ULDAMAN)
    expect(#questIds > 0, "Uldaman has its quests")
    for _, questId in ipairs(questIds) do
        expect(isListed[questId], "Uldaman's quest " .. questId .. " is one the journal lists")
    end
end

-- Scarlet Monastery's four wings are one dungeon, with every wing's quests
do
    local wings = {
        "Scarlet Monastery: Armory",
        "Scarlet Monastery: Cathedral",
        "Scarlet Monastery: Graveyard",
        "Scarlet Monastery: Library",
    }
    for _, wing in ipairs(wings) do
        expect(addon.Database.getDungeonByName(wing) == nil, wing .. " is no dungeon of its own")
    end
    local isListed = readJournalQuests(wings)
    for _, questId in ipairs(addon.Availability.getZoneQuestIds(SCARLET_MONASTERY)) do
        expect(isListed[questId], "the Scarlet Monastery's quest " .. questId .. " is one a wing's page lists")
    end
    expect(addon.Database.getDungeonByName("Tier 0.5") == nil, "a quest chain's page is no dungeon")
end

-- On the Badlands map, Uldaman's mark at its front door
key("M")
wait(0.8)
local map = G.WorldMapFrame
map:SetMapID(1418)
wait(0.8)
local mark
for _, layer in ipairs({ map:GetCanvas():GetChildren() }) do
    for _, child in ipairs({ layer:GetChildren() }) do
        if child.mark and child.mark.kind == "dungeon" and child.mark.dungeonId == ULDAMAN and child:IsShown() then
            mark = child.mark
        end
    end
end
expect(mark ~= nil, "Uldaman has its mark")
if mark then
    expect(
        math.abs(mark.x - 0.446) < 0.01 and math.abs(mark.y - 0.121) < 0.01,
        string.format("the mark stands at the front door (at %.3f, %.3f)", mark.x, mark.y)
    )
end
saveScene("uldaman")
